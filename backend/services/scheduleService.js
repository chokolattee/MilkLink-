// Donation pickup scheduling: requests, confirmation, assignment, rescheduling.
const { Schedule, Donor, User, Counter, Outpost } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { hasPermission, holderFilter } = require('../utils/permissions');
const { applyScope, assertInScope } = require('../utils/scope');
const audit = require('./auditService');
const notifications = require('./notificationService');
const addressBook = require('./addressBookService');
const env = require('../config/env');
const rules = require('../utils/workflowRules');

const OPEN = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];
const isStaff = (user) => hasPermission(user, 'collection.manage');

// One collector cannot be at two pickups within this window.
const PICKUP_GAP_MS = 60 * 60 * 1000;

function dayBounds(at) {
  const d = new Date(at);
  const start = new Date(d.getFullYear(), d.getMonth(), d.getDate());
  return { $gte: start, $lt: new Date(start.getTime() + 24 * 60 * 60 * 1000) };
}

/** A donor may have one open collection request per day. */
async function assertNoDuplicate(donorId, at, excludeId = null) {
  const filter = { donor: donorId, status: { $in: OPEN }, pickupAt: dayBounds(at) };
  if (excludeId) filter._id = { $ne: excludeId };
  if (await Schedule.exists(filter)) {
    throw ApiError.conflict('You already have an open collection request on this day. Reschedule or cancel it instead.');
  }
}

/** Assigned collection personnel cannot hold two pickups less than an hour apart. */
async function assertPersonnelFree(personnelId, at, excludeId) {
  if (!personnelId) return;
  const t = new Date(at).getTime();
  const clash = await Schedule.findOne({
    _id: { $ne: excludeId },
    assignedPersonnel: personnelId,
    collectionMethod: { $ne: 'DropOff' },
    status: { $in: OPEN },
    pickupAt: { $gt: new Date(t - PICKUP_GAP_MS), $lt: new Date(t + PICKUP_GAP_MS) },
  }).select('scheduleCode pickupAt');
  if (clash) {
    throw ApiError.conflict(`This collector already has pickup ${clash.scheduleCode} within an hour of that time. Choose another collector or time.`);
  }
}

async function loadActiveOutpost(name) {
  if (!name) throw ApiError.badRequest('Choose a collection post for drop-off', [{ field: 'outpost', message: 'Choose a collection post' }]);
  const outpost = await Outpost.findOne({ name, active: true });
  if (!outpost) throw ApiError.badRequest('This collection post is not available. Choose another one.', [{ field: 'outpost', message: 'Not available' }]);
  return outpost;
}

/**
 * Only verified donors whose screening is Pending or Qualified, and whose
 * recorded child date of birth is still within the postpartum period, can
 * request pickups or have milk collected. Milk of a Pending donor is held as
 * "Raw Milk Awaiting Donor Screening" and cannot move on until the donor is
 * Qualified (donationService.setScreening).
 */
async function loadEligibleDonor(donorId) {
  const donor = await Donor.findById(donorId);
  if (!donor || donor.archivedAt) throw ApiError.notFound('Donor not found');
  if (donor.verificationStatus !== 'Verified') {
    throw ApiError.conflict('Only donors with an approved application can request pickups or record donations');
  }
  if (!rules.canRequestPickup(donor.eligibilityStatus)) {
    throw ApiError.conflict(`This donor is ${donor.eligibilityStatus.replace(/(?<=[a-z])(?=[A-Z])/g, ' ')} and cannot request pickups or donate`);
  }
  const postpartum = rules.postpartumEligibility(donor.children, env.policies.donorPostpartumEligibilityMonths);
  if (!postpartum.unknown && !postpartum.eligible) throw ApiError.conflict(`Not eligible: ${postpartum.reason}`);
  return donor;
}

function formatAddress(donor) {
  return [donor.address.houseNumber, donor.address.street, donor.address.barangay, donor.address.city].filter(Boolean).join(', ');
}

async function notifyDonor(schedule, title, body) {
  const donor = await Donor.findById(schedule.donor).select('user');
  if (donor && donor.user) {
    await notifications.notify(donor.user, {
      type: 'schedule.updated',
      title,
      body,
      link: { entityType: 'Schedule', entityId: schedule._id },
      dedupeKey: `schedule:${schedule._id}:${schedule.status}:${schedule.updatedAt?.getTime() || Date.now()}`,
    });
  }
}

async function create(req, input, idempotencyKey = null) {
  if (idempotencyKey) {
    const existing = await Schedule.findOne({ idempotencyKey });
    if (existing) return existing;
  }
  const staff = isStaff(req.user);
  const donorId = staff ? input.donorId : req.user.donor;
  if (!donorId) throw ApiError.badRequest(staff ? 'donorId is required' : 'No donor profile is linked to this account');
  if (!staff && input.donorId && String(input.donorId) !== String(req.user.donor)) throw ApiError.forbidden();
  if (staff && input.outpost) assertInScope(req.user, 'outpost', input.outpost);

  const donor = await loadEligibleDonor(donorId);
  const open = await Schedule.countDocuments({ donor: donor._id, status: { $in: OPEN } });
  if (open >= 3) throw ApiError.conflict('This donor already has 3 open pickup schedules');
  await assertNoDuplicate(donor._id, input.pickupAt);

  const method = input.collectionMethod || 'Pickup';
  let pickupAddress;
  let snapshot;
  let outpostName = input.outpost;
  if (method === 'DropOff') {
    const outpost = await loadActiveOutpost(input.outpost);
    outpostName = outpost.name;
    pickupAddress = [outpost.address, outpost.barangay].filter(Boolean).join(', ') || outpost.name;
  } else {
    if (input.addressId) {
      // Copy the chosen address now so later address book edits leave this request unchanged.
      snapshot = addressBook.snapshot(donor, input.addressId);
      pickupAddress = [addressBook.formatLine(snapshot), snapshot.landmark && `Landmark: ${snapshot.landmark}`].filter(Boolean).join(' · ');
    } else {
      pickupAddress = input.pickupAddress || formatAddress(donor);
    }
    if (!pickupAddress || !pickupAddress.trim()) {
      throw ApiError.badRequest('Enter the complete pickup address', [{ field: 'pickupAddress', message: 'Required' }]);
    }
  }
  // Child the milk is for: the one chosen (must be registered to this donor), the only
  // registered child, or none. A donor with several children must choose; staff may leave it.
  let child = null;
  if (input.childId) {
    const found = donor.children.find((c) => String(c._id) === String(input.childId));
    if (!found) throw ApiError.badRequest('Choose one of your registered children', [{ field: 'childId', message: 'Not a registered child of this donor' }]);
    child = found._id;
  } else if (donor.children.length === 1) {
    child = donor.children[0]._id;
  } else if (donor.children.length > 1 && !staff) {
    throw ApiError.badRequest('Choose which child this milk is for', [{ field: 'childId', message: 'Required' }]);
  }

  const contactNumber = snapshot?.contactNumber || input.contactNumber || donor.contactNumber;
  if (!contactNumber) throw ApiError.badRequest('Enter a contact number', [{ field: 'contactNumber', message: 'Required' }]);

  let schedule;
  try {
    schedule = await Schedule.create({
      idempotencyKey,
      scheduleCode: await Counter.next('SC'),
      donor: donor._id,
      donorName: donor.fullName,
      contactNumber,
      collectionMethod: method,
      pickupAddress: pickupAddress.slice(0, 300),
      pickupAt: input.pickupAt,
      outpost: outpostName,
      contactPerson: snapshot?.contactPerson || input.contactPerson,
      child,
      pickupAddressSnapshot: snapshot,
      notes: input.notes,
      // The donor's estimated total only; per-bag entries are not accepted.
      estimatedVolume: input.estimatedVolume != null ? input.estimatedVolume : null,
      estimatedVolumeUnit: input.estimatedVolume != null ? input.estimatedVolumeUnit : null,
      // mL value computed here, never trusted from the client.
      estimatedVolumeMl: input.estimatedVolume != null ? rules.toMl(input.estimatedVolume, input.estimatedVolumeUnit) || 0 : 0,
      // Donor requests wait for staff confirmation; staff-created ones are confirmed.
      status: staff ? 'Scheduled' : 'Requested',
    });
  } catch (err) {
    if (err && err.code === 11000 && idempotencyKey) return Schedule.findOne({ idempotencyKey });
    throw err;
  }
  await audit.log({ req, action: 'schedule.created', entityType: 'Schedule', entityId: schedule._id, details: { by: staff ? 'staff' : 'donor' } });
  if (staff) {
    await notifyDonor(schedule, 'Collection scheduled', 'A milk collection was scheduled for you. Open MilkLink for the date and time.');
  } else {
    await notifications.notifyMany(await notifications.staffWith('collection.manage'), {
      type: 'schedule.requested',
      title: 'New collection request',
      body: `${schedule.collectionMethod === 'DropOff' ? 'Drop-off' : 'Pickup'} request ${schedule.scheduleCode} is waiting for confirmation.`,
      link: { entityType: 'Schedule', entityId: schedule._id },
      dedupeKey: `schedule-new:${schedule._id}`,
    });
  }
  return schedule;
}

async function list(req, query, pagination) {
  const filter = {};
  if (query.status) filter.status = query.status;
  if (query.donor) filter.donor = query.donor;
  if (query.outpost) filter.outpost = query.outpost;
  if (query.collectionMethod === 'DropOff') filter.collectionMethod = 'DropOff';
  // Older records have no collectionMethod and are pickups.
  if (query.collectionMethod === 'Pickup') filter.collectionMethod = { $ne: 'DropOff' };
  if (query.assignedToMe === 'true') filter.assignedPersonnel = req.user._id;
  if (query.from || query.to) {
    filter.pickupAt = {};
    if (query.from) filter.pickupAt.$gte = query.from;
    if (query.to) filter.pickupAt.$lte = query.to;
  }
  applyScope(filter, req.user, 'outpost', 'outpost');
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ scheduleCode: rx }, { donorName: rx }];
  const sort = sortFrom(query.sort, { scheduleCode: 'scheduleCode', pickupAt: 'pickupAt', donorName: 'donorName', status: 'status', outpost: 'outpost' }, { pickupAt: 1 });
  return paginate(Schedule, filter, pagination, { sort, populate: { path: 'assignedPersonnel', select: 'fullName username contactNumber' } });
}

async function mine(user) {
  if (!user.donor) return [];
  // Donors see the collector's name only; manual contact numbers stay with staff.
  const schedules = await Schedule.find({ donor: user.donor })
    .sort({ pickupAt: -1 })
    .limit(50)
    .select('-manualPersonnel.contactNumber -assignmentHistory')
    .populate('assignedPersonnel', 'fullName')
    .populate('donation', 'donationStage');
  // Workflow stage shown to the donor (statuses.json donationStages): the stored
  // donationStage once milk is collected, else the pickup request's stage.
  const donor = await Donor.findById(user.donor).select('eligibilityStatus');
  const { bloodScreeningOf } = require('./donorService');
  const blood = await bloodScreeningOf(user.donor);
  return schedules.map((s) => {
    const json = s.toJSON();
    const donation = s.donation && s.donation.donationStage ? s.donation : null;
    json.stage = donation ? donation.donationStage : rules.pickupRequestStage(s, donor && donor.eligibilityStatus, blood.recorded);
    // Keep the donation reference as an id, as before.
    json.donation = donation ? donation._id : s.donation || null;
    return json;
  });
}

async function load(req, id) {
  const s = await Schedule.findById(id);
  if (!s) throw ApiError.notFound('Schedule not found');
  const owner = req.user.donor && String(req.user.donor) === String(s.donor);
  if (!owner && !isStaff(req.user)) throw ApiError.notFound('Schedule not found');
  if (!owner && s.outpost) assertInScope(req.user, 'outpost', s.outpost);
  return { s, owner };
}

/**
 * One schedule for staff, for example to show the donor's estimated total on
 * Record Collection. The estimate is never the collection record: the actual
 * collected volume staff enter on the Donation is.
 */
async function get(req, id) {
  const { s } = await load(req, id);
  await s.populate('assignedPersonnel', 'fullName username contactNumber');
  const out = s.toJSON();
  // The child's name comes from the donor's registered children (null when not set).
  if (s.child) {
    const donor = await Donor.findById(s.donor).select('children._id children.name').lean();
    out.childName = donor?.children?.find((c) => String(c._id) === String(s.child))?.name || null;
  } else {
    out.childName = null;
  }
  // The schedule stores the outpost by name; attach that Outpost record (or null).
  // Hospital pickups without an outpost stay without one.
  out.outpostDetails = s.outpost
    ? await Outpost.findOne({ name: s.outpost }).select('name barangay address contactPerson contactNumber operatingDays operatingHours active isSample').lean()
    : null;
  return out;
}

function assertOpen(s) {
  if (!OPEN.includes(s.status)) throw ApiError.conflict(`Schedule is already ${s.status}`);
}

async function confirm(req, id) {
  const { s } = await load(req, id);
  if (s.status !== 'Requested') throw ApiError.conflict('Only requested pickups can be confirmed');
  // The donor's screening may have changed since the request was made.
  await loadEligibleDonor(s.donor);
  if (s.collectionMethod === 'DropOff') await loadActiveOutpost(s.outpost);
  s.status = 'Scheduled';
  await s.save();
  await audit.log({ req, action: 'schedule.confirmed', entityType: 'Schedule', entityId: s._id });
  await notifyDonor(
    s,
    s.collectionMethod === 'DropOff' ? 'Drop-off confirmed' : 'Pickup confirmed',
    `Your ${s.collectionMethod === 'DropOff' ? `drop-off at ${s.outpost}` : 'pickup request'} was confirmed. Open MilkLink for details.`
  );
  return s;
}

/** Staff decline a request that cannot proceed (e.g. no collection team available). */
async function reject(req, id, reason) {
  const { s } = await load(req, id);
  if (!isStaff(req.user)) throw ApiError.forbidden();
  if (s.status !== 'Requested') throw ApiError.conflict('Only requests pending confirmation can be rejected');
  s.status = 'Rejected';
  s.notes = [s.notes, `Rejected: ${reason}`].filter(Boolean).join('\n').slice(0, 2000);
  await s.save();
  await audit.log({ req, action: 'schedule.rejected', entityType: 'Schedule', entityId: s._id, details: { reason } });
  await notifyDonor(s, 'Collection request not approved', `Request ${s.scheduleCode} could not be scheduled: ${reason}`);
  return s;
}

/** Staff finalize a collected request once the milk is recorded. */
async function complete(req, id) {
  const { s } = await load(req, id);
  if (!isStaff(req.user)) throw ApiError.forbidden();
  if (s.status !== 'Collected') throw ApiError.conflict('Only collected requests can be completed');
  if (!s.donation) throw ApiError.conflict('Record the donation before completing this request');
  s.status = 'Completed';
  await s.save();
  await audit.log({ req, action: 'schedule.completed', entityType: 'Schedule', entityId: s._id });
  await notifyDonor(s, 'Donation collection completed', `Collection ${s.scheduleCode} is complete. Thank you for donating milk.`);
  return s;
}

/**
 * Minimal lookup of donors who may donate, for collection staff who do not
 * hold donors.manage. Returns no medical or screening details.
 */
async function eligibleDonors({ q, id }) {
  const filter = { verificationStatus: 'Verified', eligibilityStatus: { $in: ['Pending', 'Qualified'] }, archivedAt: null };
  if (id) filter._id = id;
  const rx = searchRegex(q);
  if (rx) filter.$or = [{ donorCode: rx }, { firstName: rx }, { lastName: rx }, { contactNumber: rx }];
  const donors = await Donor.find(filter).select('donorCode firstName middleName lastName contactNumber address children._id children.name').sort({ lastName: 1 }).limit(30);
  return donors.map((d) => ({
    _id: d._id,
    donorCode: d.donorCode,
    fullName: d.fullName,
    contactNumber: d.contactNumber,
    address: formatAddress(d),
    children: d.children.map((c) => ({ _id: c._id, name: c.name })),
  }));
}

/**
 * Lists staff accounts who can be assigned to pickups, optionally searched by
 * name, username, email or contact number. Donor and recipient accounts never match.
 */
async function personnel(req, { q } = {}) {
  // Accounts with Collection Schedules access (any Staff/Admin holding it, and every SuperAdmin).
  const filter = { accountStatus: 'Active', $and: [holderFilter('schedules:view')] };
  const rx = searchRegex(q);
  if (rx) filter.$and.push({ $or: [{ fullName: rx }, { username: rx }, { email: rx }, { contactNumber: rx }] });
  return User.find(filter).select('fullName username role contactNumber outposts').sort({ fullName: 1 }).limit(rx ? 30 : 200);
}

/**
 * Assigns an existing staff account ({ personnelId }) or a collector without an
 * account ({ manual: { fullName, contactNumber } }). A manual collector gets no
 * user account and no in-app notification; staff coordinate by phone.
 */
/**
 * Writes an assignment as one atomic update. Only the assignment fields are
 * validated, so an older schedule whose unrelated fields no longer meet the
 * current schema (for example a missing contact number) can still be assigned;
 * a full document save() rejected those with a generic "Validation failed".
 * The status filter also stops a race with a concurrent cancel or completion.
 */
async function writeAssignment(s, update) {
  const updated = await Schedule.findOneAndUpdate(
    { _id: s._id, status: { $in: OPEN.filter((x) => x !== 'Requested') } },
    update,
    { returnDocument: 'after', runValidators: true }
  ).populate('assignedPersonnel', 'fullName username contactNumber');
  if (!updated) throw ApiError.conflict('This schedule changed while you were assigning personnel. Reload and try again.');
  return updated;
}

async function assign(req, id, { personnelId, manual }) {
  const { s } = await load(req, id);
  assertOpen(s);
  if (s.status === 'Requested') throw ApiError.conflict('Confirm the request before assigning collection personnel');

  if (manual) {
    const entry = { fullName: manual.fullName };
    if (manual.contactNumber) entry.contactNumber = manual.contactNumber;
    const updated = await writeAssignment(s, {
      $set: { assignedPersonnel: null, manualPersonnel: entry, status: 'Assigned' },
      $push: { assignmentHistory: { manualName: entry.fullName, manualContact: entry.contactNumber, by: req.user._id, at: new Date() } },
    });
    await audit.log({ req, action: 'schedule.assigned', entityType: 'Schedule', entityId: s._id, details: { manualPersonnel: entry.fullName } });
    await notifyDonor(updated, 'Pickup assigned', 'Staff have been assigned to your milk pickup.');
    return updated;
  }

  const person = await User.findById(personnelId);
  if (!person || person.accountStatus !== 'Active' || !hasPermission(person, 'schedules:view')) {
    throw ApiError.badRequest('Choose active staff with collection permission', [{ field: 'personnelId', message: 'This account cannot be assigned to pickups' }]);
  }
  if (s.collectionMethod !== 'DropOff') await assertPersonnelFree(person._id, s.pickupAt, s._id);
  const updated = await writeAssignment(s, {
    $set: { assignedPersonnel: person._id, status: 'Assigned' },
    $unset: { manualPersonnel: 1 },
    $push: { assignmentHistory: { personnel: person._id, by: req.user._id, at: new Date() } },
  });
  await audit.log({ req, action: 'schedule.assigned', entityType: 'Schedule', entityId: s._id, details: { personnel: String(person._id) } });
  await notifications.notify(person._id, {
    type: 'schedule.assigned',
    title: 'New pickup assignment',
    body: `Pickup ${updated.scheduleCode} was assigned to you.`,
    link: { entityType: 'Schedule', entityId: updated._id },
    dedupeKey: `schedule-assign:${updated._id}:${updated.assignmentHistory.length}`,
  });
  await notifyDonor(updated, 'Pickup assigned', 'Staff have been assigned to your milk pickup.');
  return updated;
}

async function reschedule(req, id, { pickupAt, reason }) {
  const { s, owner } = await load(req, id);
  assertOpen(s);
  await assertNoDuplicate(s.donor, pickupAt, s._id);
  if (s.collectionMethod !== 'DropOff') await assertPersonnelFree(s.assignedPersonnel, pickupAt, s._id);
  s.rescheduleHistory.push({ from: s.pickupAt, to: pickupAt, reason, by: req.user._id });
  s.pickupAt = pickupAt;
  // A donor's change needs staff confirmation again.
  s.status = owner && !isStaff(req.user) ? 'Requested' : 'Rescheduled';
  await s.save();
  await audit.log({ req, action: 'schedule.rescheduled', entityType: 'Schedule', entityId: s._id });
  if (!owner) await notifyDonor(s, 'Pickup rescheduled', 'Your milk pickup was moved to a new date or time.');
  return s;
}

async function cancel(req, id, reason) {
  const { s, owner } = await load(req, id);
  assertOpen(s);
  s.status = 'Cancelled';
  s.notes = [s.notes, `Cancelled: ${reason}`].filter(Boolean).join('\n').slice(0, 2000);
  await s.save();
  await audit.log({ req, action: 'schedule.cancelled', entityType: 'Schedule', entityId: s._id, details: { reason } });
  if (!owner) await notifyDonor(s, 'Pickup cancelled', 'Your milk pickup was cancelled. Open MilkLink for details.');
  return s;
}

async function markMissed(req, id, reason) {
  const { s } = await load(req, id);
  if (!isStaff(req.user)) throw ApiError.forbidden();
  assertOpen(s);
  s.status = 'Missed';
  s.notes = [s.notes, `Missed: ${reason}`].filter(Boolean).join('\n').slice(0, 2000);
  await s.save();
  await audit.log({ req, action: 'schedule.missed', entityType: 'Schedule', entityId: s._id });
  return s;
}

module.exports = {
  OPEN, loadEligibleDonor, create, list, mine, get, confirm, reject, complete, eligibleDonors, personnel, assign, reschedule, cancel, markMissed,
};
