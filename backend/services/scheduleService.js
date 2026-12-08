// Donation pickup scheduling: requests, confirmation, assignment, rescheduling.
const { Schedule, Donor, User, Counter } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { hasPermission } = require('../utils/permissions');
const { applyScope, assertInScope } = require('../utils/scope');
const audit = require('./auditService');
const notifications = require('./notificationService');

const OPEN = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];
const isStaff = (user) => hasPermission(user, 'collection.manage');

/** Only verified, eligible, active donors can schedule or donate. */
async function loadEligibleDonor(donorId) {
  const donor = await Donor.findById(donorId);
  if (!donor || donor.archivedAt) throw ApiError.notFound('Donor not found');
  if (donor.verificationStatus !== 'Verified' || donor.eligibilityStatus !== 'Eligible') {
    throw ApiError.conflict('Only verified donors marked Eligible can schedule or record donations');
  }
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

  let schedule;
  try {
    schedule = await Schedule.create({
      idempotencyKey,
      scheduleCode: await Counter.next('SC'),
      donor: donor._id,
      donorName: donor.fullName,
      contactNumber: donor.contactNumber,
      pickupAddress: input.pickupAddress || formatAddress(donor),
      pickupAt: input.pickupAt,
      outpost: input.outpost,
      contactPerson: input.contactPerson,
      notes: input.notes,
      status: staff ? 'Scheduled' : 'Requested',
    });
  } catch (err) {
    if (err && err.code === 11000 && idempotencyKey) return Schedule.findOne({ idempotencyKey });
    throw err;
  }
  await audit.log({ req, action: 'schedule.created', entityType: 'Schedule', entityId: schedule._id, details: { by: staff ? 'staff' : 'donor' } });
  if (staff) await notifyDonor(schedule, 'Pickup scheduled', 'A milk pickup was scheduled for you. Open MilkLink for the date and time.');
  return schedule;
}

async function list(req, query, pagination) {
  const filter = {};
  if (query.status) filter.status = query.status;
  if (query.donor) filter.donor = query.donor;
  if (query.outpost) filter.outpost = query.outpost;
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
  return paginate(Schedule, filter, pagination, { sort, populate: { path: 'assignedPersonnel', select: 'fullName' } });
}

async function mine(user) {
  if (!user.donor) return [];
  return Schedule.find({ donor: user.donor }).sort({ pickupAt: -1 }).limit(50).populate('assignedPersonnel', 'fullName');
}

async function load(req, id) {
  const s = await Schedule.findById(id);
  if (!s) throw ApiError.notFound('Schedule not found');
  const owner = req.user.donor && String(req.user.donor) === String(s.donor);
  if (!owner && !isStaff(req.user)) throw ApiError.notFound('Schedule not found');
  if (!owner && s.outpost) assertInScope(req.user, 'outpost', s.outpost);
  return { s, owner };
}

function assertOpen(s) {
  if (!OPEN.includes(s.status)) throw ApiError.conflict(`Schedule is already ${s.status}`);
}

async function confirm(req, id) {
  const { s } = await load(req, id);
  if (s.status !== 'Requested') throw ApiError.conflict('Only requested pickups can be confirmed');
  s.status = 'Scheduled';
  await s.save();
  await audit.log({ req, action: 'schedule.confirmed', entityType: 'Schedule', entityId: s._id });
  await notifyDonor(s, 'Pickup confirmed', 'Your pickup request was confirmed. Open MilkLink for details.');
  return s;
}

/**
 * Minimal lookup of donors who may donate, for collection staff who do not
 * hold donors.manage. Returns no medical or screening details.
 */
async function eligibleDonors({ q, id }) {
  const filter = { verificationStatus: 'Verified', eligibilityStatus: 'Eligible', archivedAt: null };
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

/** Lists staff who can be assigned to pickups. */
async function personnel(req) {
  const filter = { accountStatus: 'Active', $or: [{ role: 'Staff', permissions: 'collection.manage' }, { role: { $in: ['Admin', 'SuperAdmin'] } }] };
  return User.find(filter).select('fullName role outposts').sort({ fullName: 1 }).limit(200);
}

async function assign(req, id, personnelId) {
  const { s } = await load(req, id);
  assertOpen(s);
  const person = await User.findById(personnelId);
  if (!person || person.accountStatus !== 'Active' || !hasPermission(person, 'collection.manage')) {
    throw ApiError.badRequest('Choose active staff with collection permission');
  }
  s.assignedPersonnel = person._id;
  s.assignmentHistory.push({ personnel: person._id, by: req.user._id });
  s.status = 'Assigned';
  await s.save();
  await audit.log({ req, action: 'schedule.assigned', entityType: 'Schedule', entityId: s._id, details: { personnel: String(person._id) } });
  await notifications.notify(person._id, {
    type: 'schedule.assigned',
    title: 'New pickup assignment',
    body: `Pickup ${s.scheduleCode} was assigned to you.`,
    link: { entityType: 'Schedule', entityId: s._id },
    dedupeKey: `schedule-assign:${s._id}:${s.assignmentHistory.length}`,
  });
  await notifyDonor(s, 'Pickup assigned', 'Staff have been assigned to your milk pickup.');
  return s;
}

async function reschedule(req, id, { pickupAt, reason }) {
  const { s, owner } = await load(req, id);
  assertOpen(s);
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

module.exports = { OPEN, loadEligibleDonor, create, list, mine, confirm, eligibleDonors, personnel, assign, reschedule, cancel, markMissed };
