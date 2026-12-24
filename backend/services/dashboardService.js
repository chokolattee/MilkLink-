// Phase 8: one portal summary per role. Each section appears only for users who
// may act on it, so specialized staff (laboratory, pasteurization, delivery)
// see their own work queues.
const {
  Donor, Recipient, DonorApplication, RecipientApplication, Schedule, Donation, MilkBatch, Request, User,
  Announcement, Article, Event, AuditLog,
} = require('../models');
const { hasPermission, isAdmin, isDonorAccount, isRecipientAccount } = require('../utils/permissions');
const { statuses } = require('../config/contracts');
const { applyScope } = require('../utils/scope');
const { AWAITING_DONOR_STAGES } = require('../utils/workflowRules');
const content = require('./contentService');

const startOfDay = () => new Date(new Date().setHours(0, 0, 0, 0));
const endOfDay = () => new Date(new Date().setHours(23, 59, 59, 999));
const OPEN_SCHEDULE = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];
const OPEN_REQUEST = { $in: ['Pending', 'Reserved'] };
const countMap = (rows) => Object.fromEntries(rows.map((r) => [r._id, r.count]));

async function news(user) {
  const now = new Date();
  const [annFilter, eventFilter, articleFilter] = await Promise.all([
    content.visibleFor('announcements', user, now),
    content.visibleFor('events', user, now),
    content.visibleFor('articles', user, now),
  ]);
  const [announcements, events, articles] = await Promise.all([
    Announcement.find(annFilter).sort({ publicationDate: -1 }).limit(3).select('title publicationDate category'),
    Event.find({ ...eventFilter, date: { $gte: startOfDay() } }).sort({ date: 1 }).limit(3).select('title date time venue'),
    Article.find(articleFilter).sort({ publicationDate: -1 }).limit(3).select('title summary publicationDate category'),
  ]);
  return { announcements, events, articles };
}

// Donor portal figures. A donation counts toward the donated volume unless its
// milk was Rejected. "Completed" means its batch was approved for dispensing;
// anything else still open is "pending".
const VALID_DONATION = { donationStage: { $ne: 'Rejected' } };

async function donorPortal(user) {
  const donor = user.donor ? await Donor.findById(user.donor).select('donorCode eligibilityStatus verificationStatus') : null;
  if (!donor) return { donor: null };
  const [upcoming, totals, all] = await Promise.all([
    Schedule.find({ donor: donor._id, status: { $in: OPEN_SCHEDULE } }).sort({ pickupAt: 1 }).limit(3).select('scheduleCode pickupAt status outpost'),
    Donation.aggregate([
      { $match: { donor: donor._id, ...VALID_DONATION } },
      {
        $group: {
          _id: null,
          count: { $sum: 1 },
          volumeMl: { $sum: '$totalVolumeMl' },
          last: { $max: '$collectionDate' },
          completed: { $sum: { $cond: [{ $eq: ['$donationStage', 'Completed'] }, 1, 0] } },
        },
      },
    ]),
    Donation.countDocuments({ donor: donor._id }),
  ]);
  const t = totals[0] || { count: 0, volumeMl: 0, last: null, completed: 0 };
  return {
    donor,
    upcomingPickups: upcoming,
    donations: {
      count: t.count,
      volumeMl: t.volumeMl,
      lastCollectionDate: t.last,
      completed: t.completed,
      pending: t.count - t.completed,
      recordedTotal: all,
    },
  };
}

// Request groups shown on the recipient portal.
const REQUEST_GROUPS = {
  pending: ['Pending'],
  reserved: ['Reserved'],
  fulfilled: ['Done'],
};

async function recipientPortal(user) {
  const recipient = user.recipient ? await Recipient.findById(user.recipient).select('recipientCode status child.name assessment') : null;
  if (!recipient) return { recipient: null };
  const [latest, byStatus] = await Promise.all([
    Request.findOne({ recipient: recipient._id }).sort({ requestDate: -1 }).select('requestNumber status requestedQuantityMl dailyVolumeMl durationDays requestDate'),
    Request.aggregate([{ $match: { recipient: recipient._id } }, { $group: { _id: '$status', count: { $sum: 1 } } }]),
  ]);
  const counts = countMap(byStatus);
  const sum = (list) => list.reduce((n, s) => n + (counts[s] || 0), 0);
  const a = recipient.assessment;
  return {
    recipient: { recipientCode: recipient.recipientCode, status: recipient.status, childName: recipient.child.name },
    assessment: a ? { assessedQuantityMl: a.assessedQuantityMl, periodStart: a.periodStart, periodEnd: a.periodEnd } : null,
    latestRequest: latest,
    requestStats: {
      total: Object.values(counts).reduce((n, c) => n + c, 0),
      pending: sum(REQUEST_GROUPS.pending),
      reserved: sum(REQUEST_GROUPS.reserved),
      fulfilled: sum(REQUEST_GROUPS.fulfilled),
      byStatus: counts,
    },
  };
}

/** Work queues: counts of items waiting for the user's permissions. */
async function staffQueues(user) {
  const can = (...p) => hasPermission(user, ...p);
  const q = {};
  const jobs = [];
  const add = (key, promise) => jobs.push(promise.then((v) => { q[key] = v; }));

  if (can('donors.manage')) add('donorApplications', DonorApplication.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }));
  if (can('recipients.manage')) add('recipientApplications', RecipientApplication.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }));
  if (can('collection.manage')) {
    add('pickupRequests', Schedule.countDocuments(applyScope({ status: 'Requested' }, user, 'outpost', 'outpost')));
    add('pickupsToday', Schedule.countDocuments(applyScope({ status: { $in: OPEN_SCHEDULE }, pickupAt: { $gte: startOfDay(), $lte: endOfDay() } }, user, 'outpost', 'outpost')));
    add('myPickupsToday', Schedule.countDocuments({ assignedPersonnel: user._id, status: { $in: OPEN_SCHEDULE }, pickupAt: { $gte: startOfDay(), $lte: endOfDay() } }));
  }
  // Collected donations whose milk is in stage A, waiting on the donor screening decision.
  if (can('laboratory.manage', 'donors.manage')) add('donationsAwaitingDonorScreening', Donation.countDocuments({ donationStage: { $in: AWAITING_DONOR_STAGES } }));
  if (can('laboratory.manage')) add('labTestsWaiting', MilkBatch.countDocuments({ status: { $in: ['PrePasteurizationTesting', 'PostPasteurizationTesting'] } }));
  if (can('pasteurization.manage')) {
    // Stage B raw milk not yet in a batch.
    add('milkAwaitingBatch', Donation.countDocuments({ milkStage: 'RawForPasteurization', inventoryState: 'InStock', batch: null }));
    add('batchesInProcess', MilkBatch.countDocuments({ status: { $in: ['Draft', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling'] } }));
  }
  if (can('requests.manage')) {
    add('requestsPending', Request.countDocuments({ status: 'Pending' }));
    // Reserved and not yet dispensed / dispensed and waiting for the signed hand-over.
    add('requestsToDispense', Request.countDocuments({ status: 'Reserved', 'dispensing.releaseDate': null }));
    add('requestsAwaitingHandover', Request.countDocuments({ status: 'Reserved', 'dispensing.releaseDate': { $ne: null } }));
    add('requestsDone', Request.countDocuments({ status: 'Done' }));
  }
  if (can('recipients.manage', 'requests.manage')) add('registeredRecipients', Recipient.countDocuments({ archivedAt: null, status: 'Active' }));
  if (can('inventory.manage')) {
    const soon = new Date(Date.now() + 7 * 86400000);
    add('batchesExpiringIn7Days', MilkBatch.countDocuments({ status: 'Approved', availableVolumeMl: { $gt: 0 }, 'expiration.expirationDate': { $ne: null, $lte: soon } }));
  }
  await Promise.all(jobs);
  return q;
}

/** Requested, reserved and dispensed totals over requests that were not canceled. */
async function quantitySummary() {
  const [q] = await Request.aggregate([
    { $match: { status: { $ne: 'Canceled' } } },
    {
      $group: {
        _id: null,
        requestedMl: { $sum: '$requestedQuantityMl' },
        reservedMl: { $sum: { $ifNull: ['$reservation.reservedQuantityMl', 0] } },
        dispensedMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } },
      },
    },
  ]);
  return q ? { requestedMl: q.requestedMl, reservedMl: q.reservedMl, dispensedMl: q.dispensedMl } : { requestedMl: 0, reservedMl: 0, dispensedMl: 0 };
}

/**
 * Donation inventory per Stage A-D (statuses.json milkStages): each in-stock
 * donation counted once by its actual collected volume. Batch volume is never
 * added on top, so nothing is counted twice.
 */
async function stockSummary() {
  const rows = await Donation.aggregate([
    { $match: { inventoryState: 'InStock', milkStage: { $in: statuses.milkStages } } },
    { $group: { _id: '$milkStage', units: { $sum: 1 }, volumeMl: { $sum: '$totalVolumeMl' } } },
  ]);
  const byStage = Object.fromEntries(rows.map((r) => [r._id, r]));
  return statuses.milkStages.map((stage) => ({ stage, units: byStage[stage] ? byStage[stage].units : 0, volumeMl: byStage[stage] ? byStage[stage].volumeMl : 0 }));
}

const ACTIVE_BATCH = ['Draft', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling', 'PendingApproval'];

/** UI-3: the admin overview. Every value is computed from stored records. */
async function adminPortal(includeActivity = true) {
  const now = new Date();
  const since30 = new Date(Date.now() - 30 * 86400000);
  const [
    byStatus, byRole, openRequests,
    donorTotal, eligibleDonors, donorAppsPending, recipientsActive, recipientAppsPending,
    donationTotals, pendingScreening, pendingProcessing, activeBatches, available,
    requestsByStatus, quantities, inventoryByUnit, outposts, inpatientDeliveries, upcoming, recent,
    pendingPickupRequests,
  ] = await Promise.all([
    User.aggregate([{ $group: { _id: '$accountStatus', count: { $sum: 1 } } }]),
    User.aggregate([{ $match: { accountStatus: 'Active' } }, { $group: { _id: '$role', count: { $sum: 1 } } }]),
    Request.countDocuments({ status: OPEN_REQUEST }),
    Donor.countDocuments({ archivedAt: null }),
    Donor.countDocuments({ archivedAt: null, eligibilityStatus: 'Qualified' }),
    DonorApplication.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }),
    Recipient.countDocuments({ archivedAt: null, status: 'Active' }),
    RecipientApplication.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }),
    Donation.aggregate([{ $group: { _id: null, count: { $sum: 1 } } }]),
    Donation.countDocuments({ donationStage: { $in: AWAITING_DONOR_STAGES } }),
    Donation.countDocuments({ milkStage: 'RawForPasteurization', inventoryState: 'InStock', batch: null }),
    MilkBatch.countDocuments({ status: { $in: ACTIVE_BATCH } }),
    // Available = unreserved volume of approved, unexpired Stage D batches.
    MilkBatch.aggregate([
      { $match: { status: 'Approved', stage: 'PasteurizedForDispensing', availableVolumeMl: { $gt: 0 }, $or: [{ 'expiration.expirationDate': null }, { 'expiration.expirationDate': { $gt: now } }] } },
      { $group: { _id: null, batches: { $sum: 1 }, volumeMl: { $sum: '$availableVolumeMl' } } },
    ]),
    Request.aggregate([{ $group: { _id: '$status', count: { $sum: 1 } } }]),
    quantitySummary(),
    // Held per fridge: raw donations (A-B) on their donation, pasteurized milk (C-D) on its batch.
    Promise.all([
      Donation.aggregate([
        { $match: { inventoryState: 'InStock', milkStage: { $in: ['RawAwaitingDonorScreening', 'RawForPasteurization'] } } },
        { $group: { _id: { facility: '$facility', storageUnit: '$storageUnit' }, units: { $sum: 1 }, volumeMl: { $sum: '$totalVolumeMl' } } },
      ]),
      MilkBatch.aggregate([
        { $match: { stage: { $in: ['PasteurizedAwaitingCulture', 'PasteurizedForDispensing'] } } },
        { $group: { _id: { facility: '$facility', storageUnit: '$storageUnit' }, units: { $sum: 1 }, volumeMl: { $sum: { $subtract: ['$totalVolumeMl', { $add: ['$dispensedVolumeMl', '$discardedVolumeMl'] }] } } } },
      ]),
    ]).then(([raw, past]) => [...raw, ...past].sort((a, b) => `${a._id.facility}/${a._id.storageUnit}`.localeCompare(`${b._id.facility}/${b._id.storageUnit}`))),
    Donation.aggregate([
      { $match: { collectionOutpost: { $nin: [null, ''] } } },
      {
        $group: {
          _id: '$collectionOutpost',
          donations: { $sum: 1 },
          volumeMl: { $sum: '$totalVolumeMl' },
          last30Days: { $sum: { $cond: [{ $gte: ['$collectionDate', since30] }, 1, 0] } },
        },
      },
      { $sort: { volumeMl: -1 } },
      { $limit: 20 },
    ]),
    // Hospital deliveries: inpatient requests handed over with a signature, grouped by the facility on record.
    Request.aggregate([
      { $match: { requestType: 'Inpatient', status: 'Done' } },
      { $group: { _id: '$facility', deliveries: { $sum: 1 }, volumeMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } } } },
      { $sort: { deliveries: -1 } },
    ]),
    Schedule.find({ status: { $in: OPEN_SCHEDULE }, pickupAt: { $gte: startOfDay() } })
      .sort({ pickupAt: 1 }).limit(6).select('scheduleCode donorName pickupAt outpost status'),
    // The system-wide activity feed is audit data: only with Audit Logs access.
    includeActivity
      ? AuditLog.find().sort({ createdAt: -1 }).limit(10).select('action entityType createdAt actor').populate('actor', 'fullName role')
      : Promise.resolve([]),
    Schedule.countDocuments({ status: 'Requested' }),
  ]);
  const d = donationTotals[0] || { count: 0 };
  const a = available[0] || { batches: 0, volumeMl: 0 };
  const reqs = countMap(requestsByStatus);
  return {
    usersByStatus: countMap(byStatus),
    activeUsersByRole: countMap(byRole),
    openRequests,
    totals: {
      donors: donorTotal,
      eligibleDonors,
      pendingDonorApplications: donorAppsPending,
      registeredRecipients: recipientsActive,
      pendingRecipientApplications: recipientAppsPending,
      donations: d.count,
      // The "Total Collected Volume" summary was removed; volumes are shown per
      // donation and per storage stage instead.
      pendingPickupRequests,
      pendingScreening,
      pendingProcessing,
      activeBatches,
      availableBatches: a.batches,
      availableVolumeMl: Math.max(0, a.volumeMl),
      pendingRequests: reqs.Pending || 0,
      reservedRequests: reqs.Reserved || 0,
      completedDistributions: reqs.Done || 0,
    },
    requestsByStatus: reqs,
    requestQuantities: quantities,
    inventoryByUnit: inventoryByUnit.map((r) => ({ facility: r._id.facility || null, storageUnit: r._id.storageUnit || null, units: r.units, volumeMl: r.volumeMl })),
    outpostCollections: outposts.map((r) => ({ outpost: r._id, donations: r.donations, volumeMl: r.volumeMl, last30Days: r.last30Days })),
    inpatientDeliveries: inpatientDeliveries.map((r) => ({ facility: r._id || null, deliveries: r.deliveries, volumeMl: r.volumeMl })),
    upcomingSchedules: upcoming,
    recentActivities: recent,
  };
}

async function forUser(user) {
  const base = { role: user.role, news: await news(user) };
  // Portal comes from linked profiles, not the role name. An account with both
  // gets both summaries; `portal` names the donor one first.
  const donor = isDonorAccount(user);
  const recipient = isRecipientAccount(user);
  if (donor || recipient) {
    const [d, r] = await Promise.all([donor ? donorPortal(user) : {}, recipient ? recipientPortal(user) : {}]);
    return { ...base, portal: donor ? 'donor' : 'recipient', portals: [...(donor ? ['donor'] : []), ...(recipient ? ['recipient'] : [])], ...d, ...r };
  }
  if (user.role === 'User') return { ...base, portal: 'user' };
  // Staff and Admin without Dashboard access get the page frame but no figures.
  if (!hasPermission(user, 'home:view')) {
    return { ...base, portal: isAdmin(user) ? 'admin' : 'staff', specializations: [], queues: {}, stock: null, admin: null, requestQuantities: null, myActivity: [] };
  }
  const showStock = hasPermission(user, 'storage.manage', 'inventory.manage', 'laboratory.manage', 'pasteurization.manage', 'requests.manage');
  const showQuantities = hasPermission(user, 'requests.manage', 'inventory.manage', 'delivery.manage');
  const [queues, stock, admin, requestQuantities, myActivity] = await Promise.all([
    staffQueues(user),
    showStock ? stockSummary() : null,
    isAdmin(user) ? adminPortal(hasPermission(user, 'audit-logs:view')) : null,
    showQuantities ? quantitySummary() : null,
    // Staff see their own recent actions; admins get the whole log in `admin.recentActivities`.
    AuditLog.find({ actor: user._id }).sort({ createdAt: -1 }).limit(8).select('action entityType createdAt'),
  ]);
  // Legacy specialization names, still used by the dashboard labels.
  const specialized = user.role === 'Staff' ? ['laboratory.manage', 'pasteurization.manage', 'delivery.manage'].filter((p) => hasPermission(user, p)) : [];
  return {
    ...base,
    portal: isAdmin(user) ? 'admin' : specialized.length ? 'specialized' : 'staff',
    specializations: specialized,
    queues,
    stock,
    admin,
    requestQuantities,
    myActivity,
  };
}

module.exports = { forUser, staffQueues };
