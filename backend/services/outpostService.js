// Collection outposts. Admins manage the list; staff read active outposts to pick from.
const { Outpost, Donation, Schedule } = require('../models');
const ApiError = require('../utils/ApiError');
const { escapeRegex } = require('../utils/query');
const audit = require('./auditService');

const sameName = (name) => ({ name: new RegExp(`^${escapeRegex(name)}$`, 'i') });

async function list(query) {
  const filter = query.active === 'all' ? {} : { active: true };
  const outposts = await Outpost.find(filter).sort({ name: 1 }).limit(500).lean({ virtuals: false });
  if (query.withStats !== 'true') return outposts.map(({ __v, ...o }) => ({ ...o, id: String(o._id) }));

  // Real totals per outpost, matched on the stored outpost name.
  const names = outposts.map((o) => o.name);
  const [donations, schedules] = await Promise.all([
    Donation.aggregate([
      { $match: { collectionOutpost: { $in: names } } },
      { $group: { _id: '$collectionOutpost', donations: { $sum: 1 }, volumeMl: { $sum: '$totalVolumeMl' }, last: { $max: '$collectionDate' } } },
    ]),
    Schedule.aggregate([
      { $match: { outpost: { $in: names }, status: { $in: ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'] } } },
      { $group: { _id: '$outpost', open: { $sum: 1 } } },
    ]),
  ]);
  const d = Object.fromEntries(donations.map((r) => [r._id, r]));
  const s = Object.fromEntries(schedules.map((r) => [r._id, r.open]));
  return outposts.map(({ __v, ...o }) => ({
    ...o,
    id: String(o._id),
    stats: {
      donations: d[o.name]?.donations || 0,
      volumeMl: d[o.name]?.volumeMl || 0,
      lastCollectionDate: d[o.name]?.last || null,
      openSchedules: s[o.name] || 0,
    },
  }));
}

async function create(req, input) {
  if (await Outpost.exists(sameName(input.name))) throw ApiError.conflict('An outpost with this name already exists');
  const outpost = await Outpost.create({ ...input, createdBy: req.user._id });
  await audit.log({ req, action: 'outpost.created', entityType: 'Outpost', entityId: outpost._id, details: { name: outpost.name } });
  return outpost;
}

async function update(req, id, input) {
  const outpost = await Outpost.findById(id);
  if (!outpost) throw ApiError.notFound('Outpost not found');
  // Renaming would orphan the text stored on past schedules and donations.
  if (input.name !== undefined && input.name !== outpost.name) {
    const used = (await Donation.exists({ collectionOutpost: outpost.name })) || (await Schedule.exists({ outpost: outpost.name }));
    if (used) throw ApiError.conflict('This outpost already has schedules or donations, so its name cannot change. Deactivate it and add a new one instead.');
    if (await Outpost.exists({ ...sameName(input.name), _id: { $ne: outpost._id } })) throw ApiError.conflict('An outpost with this name already exists');
  }
  Object.assign(outpost, input);
  await outpost.save();
  await audit.log({ req, action: 'outpost.updated', entityType: 'Outpost', entityId: outpost._id, details: { fields: Object.keys(input) } });
  return outpost;
}

// Demo collection posts across Pasig City districts. Addresses are barangay-level
// placeholders and no contact numbers are invented: admins replace them with
// verified details (and clear "Sample") or deactivate them.
const SAMPLE_OUTPOSTS = [
  { name: 'Sample Post - Kapitolyo', barangay: 'Kapitolyo', operatingDays: ['Mon', 'Wed', 'Fri'], operatingHours: '8:00 AM - 12:00 PM' },
  { name: 'Sample Post - Caniogan', barangay: 'Caniogan', operatingDays: ['Tue', 'Thu'], operatingHours: '8:00 AM - 12:00 PM' },
  { name: 'Sample Post - Manggahan', barangay: 'Manggahan', operatingDays: ['Mon', 'Thu'], operatingHours: '1:00 PM - 4:00 PM' },
  { name: 'Sample Post - Rosario', barangay: 'Rosario', operatingDays: ['Tue', 'Fri'], operatingHours: '8:00 AM - 12:00 PM' },
  { name: 'Sample Post - Santolan', barangay: 'Santolan', operatingDays: ['Wed', 'Sat'], operatingHours: '9:00 AM - 1:00 PM' },
  { name: 'Sample Post - Pinagbuhatan', barangay: 'Pinagbuhatan', operatingDays: ['Mon', 'Fri'], operatingHours: '1:00 PM - 4:00 PM' },
].map((o) => ({
  ...o,
  address: `Barangay ${o.barangay}, Pasig City (sample location - not verified)`,
  contactPerson: 'To be assigned',
  isSample: true,
  active: true,
  notes: 'Sample record for setup. Replace with a verified location and contact, or deactivate.',
}));

async function createSamples(req) {
  const added = [];
  for (const s of SAMPLE_OUTPOSTS) {
    if (await Outpost.exists(sameName(s.name))) continue;
    added.push(await Outpost.create({ ...s, createdBy: req.user._id }));
  }
  await audit.log({ req, action: 'outpost.samples_created', entityType: 'Outpost', details: { count: added.length } });
  return { added: added.length, skipped: SAMPLE_OUTPOSTS.length - added.length };
}

module.exports = { list, create, update, createSamples, SAMPLE_OUTPOSTS };
