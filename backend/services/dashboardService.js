// Phase 8: one portal summary per role. Each section appears only for users who
// may act on it, so specialized staff (laboratory, pasteurization, delivery)
// see their own work queues.
const {
  Donor, Recipient, DonorApplication, RecipientApplication, Schedule, Donation, Inventory, MilkBatch, Request, User,
  Announcement, Article, Event, AuditLog,
} = require('../models');
const { hasPermission, isAdmin, isDonorAccount, isRecipientAccount } = require('../utils/permissions');
const { applyScope } = require('../utils/scope');
const content = require('./contentService');

const startOfDay = () => new Date(new Date().setHours(0, 0, 0, 0));
const endOfDay = () => new Date(new Date().setHours(23, 59, 59, 999));
const OPEN_SCHEDULE = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];
const OPEN_REQUEST = { $nin: ['Completed', 'Rejected', 'Cancelled'] };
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

// Donor portal figures. A donation counts toward the donated volume only when it
// was not cancelled and did not fail screening. "Completed" means received at the
// milk bank and cleared by screening; anything else still open is "pending".
const VALID_DONATION = { collectionStatus: { $ne: 'Cancelled' }, screeningStatus: { $ne: 'Failed' } };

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
          completed: { $sum: { $cond: [{ $and: [{ $eq: ['$collectionStatus', 'Received'] }, { $eq: ['$screeningStatus', 'Cleared'] }] }, 1, 0] } },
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
  pending: ['Submitted', 'UnderReview', 'ForCorrection'],
  approved: ['Approved', 'WaitingForMilkAvailability', 'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery'],
  fulfilled: ['Completed'],
};

async function recipientPortal(user) {
  const recipient = user.recipient ? await Recipient.findById(user.recipient).select('recipientCode status child.name assessment') : null;
  if (!recipient) return { recipient: null };
  const [latest, byStatus] = await Promise.all([
    Request.findOne({ recipient: recipient._id }).sort({ requestDate: -1 }).select('requestNumber status requestedQuantityMl approvedQuantityMl requestDate'),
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
      approved: sum(REQUEST_GROUPS.approved),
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
  if (can('storage.manage')) {
    add('donationsToReceive', Donation.countDocuments({ collectionStatus: 'Recorded' }));
    add('pendingTransfers', Inventory.countDocuments(applyScope({ pendingTransfer: { $ne: null } }, user, 'facility', 'facility')));
  }
  if (can('laboratory.manage', 'donors.manage')) add('screeningPending', Donation.countDocuments({ collectionStatus: 'Received', screeningStatus: 'Pending' }));
  if (can('laboratory.manage')) add('labTestsWaiting', MilkBatch.countDocuments({ status: { $in: ['PrePasteurizationTesting', 'PostPasteurizationTesting'] } }));
  if (can('pasteurization.manage')) {
    add('bagsAwaitingPasteurization', Inventory.countDocuments({ unitType: 'Bag', status: 'AwaitingPasteurization', pendingTransfer: null }));
    add('batchesInProcess', MilkBatch.countDocuments({ status: { $in: ['Draft', 'Pasteurization', 'Cooling'] } }));
  }
  if (can('requests.manage')) {
    add('requestsToReview', Request.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }));
    add('requestsWaitingForMilk', Request.countDocuments({ status: 'WaitingForMilkAvailability' }));
    add('requestsUnderReview', Request.countDocuments({ status: 'UnderReview' }));
    add('requestsApproved', Request.countDocuments({ status: 'Approved' }));
    add('requestsCompleted', Request.countDocuments({ status: 'Completed' }));
  }
  if (can('recipients.manage', 'requests.manage')) add('registeredRecipients', Recipient.countDocuments({ archivedAt: null, status: 'Active' }));
  if (can('inventory.manage')) {
    add('requestsToAllocate', Request.countDocuments({ status: 'Approved' }));
    add('requestsToPrepare', Request.countDocuments({ status: 'ForPreparation' }));
    const soon = new Date(Date.now() + 7 * 86400000);
    add('bottlesExpiringIn7Days', Inventory.countDocuments({ status: 'Released', expirationDate: { $ne: null, $lte: soon } }));
  }
  if (can('inventory.manage', 'delivery.manage')) {
    add('readyForRelease', Request.countDocuments({ status: 'ReadyForRelease' }));
    add('outForPickupOrDelivery', Request.countDocuments({ status: 'ForPickupOrDelivery' }));
  }
  if (can('delivery.manage')) add('myDeliveries', Request.countDocuments({ status: 'ForPickupOrDelivery', 'dispensing.deliveryDetails.courier': user._id }));
  await Promise.all(jobs);
  return q;
}

/** Requested, approved and dispensed totals over requests that were not rejected or cancelled. */
async function quantitySummary() {
  const [q] = await Request.aggregate([
    { $match: { status: { $nin: ['Rejected', 'Cancelled'] } } },
    {
      $group: {
        _id: null,
        requestedMl: { $sum: '$requestedQuantityMl' },
        approvedMl: { $sum: { $ifNull: ['$approvedQuantityMl', 0] } },
        dispensedMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } },
      },
    },
  ]);
  return q ? { requestedMl: q.requestedMl, approvedMl: q.approvedMl, dispensedMl: q.dispensedMl } : { requestedMl: 0, approvedMl: 0, dispensedMl: 0 };
}

async function stockSummary() {
  const rows = await Inventory.aggregate([
    { $match: { status: { $nin: ['Disposed'] } } },
    { $group: { _id: { status: '$status', unitType: '$unitType' }, count: { $sum: 1 }, volumeMl: { $sum: '$currentVolumeMl' } } },
  ]);
  return rows.map((r) => ({ status: r._id.status, unitType: r._id.unitType, count: r.count, volumeMl: r.volumeMl }));
}

// Stock still physically held: everything except used-up, expired or disposed units.
const HELD_STATUSES = ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'PendingApproval', 'Released'];
const ACTIVE_BATCH = ['Draft', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling', 'PendingApproval'];

/** UI-3: the admin overview. Every value is computed from stored records. */
async function adminPortal() {
  const now = new Date();
  const since30 = new Date(Date.now() - 30 * 86400000);
  const [
    byStatus, byRole, openRequests,
    donorTotal, eligibleDonors, donorAppsPending, recipientsActive, recipientAppsPending,
    donationTotals, pendingScreening, pendingProcessing, activeBatches, available,
    requestsByStatus, quantities, inventoryByUnit, outposts, inpatientDeliveries, upcoming, recent,
  ] = await Promise.all([
    User.aggregate([{ $group: { _id: '$accountStatus', count: { $sum: 1 } } }]),
    User.aggregate([{ $match: { accountStatus: 'Active' } }, { $group: { _id: '$role', count: { $sum: 1 } } }]),
    Request.countDocuments({ status: OPEN_REQUEST }),
    Donor.countDocuments({ archivedAt: null }),
    Donor.countDocuments({ archivedAt: null, eligibilityStatus: 'Eligible' }),
    DonorApplication.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }),
    Recipient.countDocuments({ archivedAt: null, status: 'Active' }),
    RecipientApplication.countDocuments({ status: { $in: ['Submitted', 'UnderReview'] } }),
    Donation.aggregate([
      { $match: { collectionStatus: { $ne: 'Cancelled' } } },
      { $group: { _id: null, count: { $sum: 1 }, volumeMl: { $sum: '$totalVolumeMl' } } },
    ]),
    Donation.countDocuments({ collectionStatus: 'Received', screeningStatus: 'Pending' }),
    Inventory.countDocuments({ unitType: 'Bag', status: 'AwaitingPasteurization' }),
    MilkBatch.countDocuments({ status: { $in: ACTIVE_BATCH } }),
    // Available = released bottles, not expired, minus what is already allocated.
    Inventory.aggregate([
      { $match: { unitType: 'Bottle', status: 'Released', $or: [{ expirationDate: null }, { expirationDate: { $gt: now } }] } },
      { $group: { _id: null, bottles: { $sum: 1 }, volumeMl: { $sum: { $subtract: ['$currentVolumeMl', '$allocatedVolumeMl'] } } } },
    ]),
    Request.aggregate([{ $group: { _id: '$status', count: { $sum: 1 } } }]),
    quantitySummary(),
    Inventory.aggregate([
      { $match: { status: { $in: HELD_STATUSES } } },
      { $group: { _id: { facility: '$facility', storageUnit: '$storageUnit' }, units: { $sum: 1 }, volumeMl: { $sum: '$currentVolumeMl' } } },
      { $sort: { '_id.facility': 1, '_id.storageUnit': 1 } },
    ]),
    Donation.aggregate([
      { $match: { collectionStatus: { $ne: 'Cancelled' }, collectionOutpost: { $nin: [null, ''] } } },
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
    // Hospital deliveries: inpatient requests whose ward acknowledged receipt, grouped by the facility on record.
    Request.aggregate([
      { $match: { requestType: 'Inpatient', 'dispensing.deliveryDetails.acknowledgedAt': { $ne: null } } },
      { $group: { _id: '$facility', deliveries: { $sum: 1 }, volumeMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } } } },
      { $sort: { deliveries: -1 } },
    ]),
    Schedule.find({ status: { $in: OPEN_SCHEDULE }, pickupAt: { $gte: startOfDay() } })
      .sort({ pickupAt: 1 }).limit(6).select('scheduleCode donorName pickupAt outpost status'),
    AuditLog.find().sort({ createdAt: -1 }).limit(10).select('action entityType createdAt actor').populate('actor', 'fullName role'),
  ]);
  const d = donationTotals[0] || { count: 0, volumeMl: 0 };
  const a = available[0] || { bottles: 0, volumeMl: 0 };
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
      collectedVolumeMl: d.volumeMl,
      pendingScreening,
      pendingProcessing,
      activeBatches,
      availableBottles: a.bottles,
      availableVolumeMl: Math.max(0, a.volumeMl),
      pendingRequests: (reqs.Submitted || 0) + (reqs.UnderReview || 0) + (reqs.ForCorrection || 0),
      approvedRequests: reqs.Approved || 0,
      completedDistributions: reqs.Completed || 0,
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
  const showStock = hasPermission(user, 'storage.manage', 'inventory.manage', 'laboratory.manage', 'pasteurization.manage', 'requests.manage');
  const showQuantities = hasPermission(user, 'requests.manage', 'inventory.manage', 'delivery.manage');
  const [queues, stock, admin, requestQuantities, myActivity] = await Promise.all([
    staffQueues(user),
    showStock ? stockSummary() : null,
    isAdmin(user) ? adminPortal() : null,
    showQuantities ? quantitySummary() : null,
    // Staff see their own recent actions; admins get the whole log in `admin.recentActivities`.
    AuditLog.find({ actor: user._id }).sort({ createdAt: -1 }).limit(8).select('action entityType createdAt'),
  ]);
  const specialized = ['laboratory.manage', 'pasteurization.manage', 'delivery.manage'].filter((p) => (user.permissions || []).includes(p));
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
