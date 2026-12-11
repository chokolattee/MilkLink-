// Donor pickup address book.
// The registered profile address is shown as the entry with id 'profile' and is
// read-only here (it changes through the profile, not the address book). Extra
// addresses live in Donor.savedAddresses; one of the two is the default.
const { Donor } = require('../models');
const ApiError = require('../utils/ApiError');
const audit = require('./auditService');

const PROFILE = 'profile';

async function loadDonor(user) {
  if (!user.donor) throw ApiError.notFound('No donor profile is linked to this account');
  const donor = await Donor.findById(user.donor);
  if (!donor || donor.archivedAt) throw ApiError.notFound('Donor not found');
  return donor;
}

/** One-line address for schedules and staff lists. */
function formatLine(a) {
  return [a.houseNumber, a.street, a.barangay, a.city].filter((x) => x && String(x).trim()).join(', ');
}

function profileEntry(donor) {
  const a = donor.address || {};
  return {
    _id: PROFILE,
    isProfile: true,
    label: 'Registered address',
    contactPerson: donor.fullName,
    contactNumber: donor.contactNumber,
    houseNumber: a.houseNumber || '',
    street: a.street || '',
    barangay: a.barangay || '',
    city: a.city || '',
    landmark: '',
  };
}

function savedEntry(s) {
  return {
    _id: String(s._id),
    isProfile: false,
    label: s.label || '',
    contactPerson: s.contactPerson,
    contactNumber: s.contactNumber,
    houseNumber: s.houseNumber || '',
    street: s.street,
    barangay: s.barangay,
    city: s.city || '',
    landmark: s.landmark || '',
  };
}

/** Every address the donor can pick, default first, each with `isDefault` and `line`. */
function entries(donor) {
  const list = [];
  if (donor.address && donor.address.street) list.push(profileEntry(donor));
  for (const s of donor.savedAddresses || []) list.push(savedEntry(s));
  // A default that no longer exists falls back to the first entry.
  const def = list.some((e) => e._id === donor.defaultAddress) ? donor.defaultAddress : list[0]?._id;
  return list
    .map((e) => ({ ...e, isDefault: e._id === def, line: formatLine(e) }))
    .sort((a, b) => Number(b.isDefault) - Number(a.isDefault));
}

async function list(user) {
  return entries(await loadDonor(user));
}

async function add(req, input) {
  const donor = await loadDonor(req.user);
  const { makeDefault, ...fields } = input;
  // Same address saved twice: reuse it instead of making a duplicate.
  const same = (donor.savedAddresses || []).find(
    (s) => formatLine(s).toLowerCase() === formatLine(fields).toLowerCase() && s.contactPerson === fields.contactPerson
  );
  let id;
  if (same) {
    id = String(same._id);
  } else {
    if ((donor.savedAddresses || []).length >= 10) throw ApiError.conflict('You can save up to 10 addresses. Edit or remove one first.');
    donor.savedAddresses.push(fields);
    id = String(donor.savedAddresses[donor.savedAddresses.length - 1]._id);
  }
  if (makeDefault) donor.defaultAddress = id;
  await donor.save();
  await audit.log({ req, action: 'donor.address.added', entityType: 'Donor', entityId: donor._id, details: { addressId: id } });
  return { address: entries(donor).find((e) => e._id === id), addresses: entries(donor) };
}

async function update(req, id, input) {
  if (id === PROFILE) throw ApiError.badRequest('Your registered address is changed from your profile, not here');
  const donor = await loadDonor(req.user);
  const s = donor.savedAddresses.id(id);
  if (!s) throw ApiError.notFound('Address not found');
  const { makeDefault, ...fields } = input;
  Object.assign(s, fields);
  if (makeDefault) donor.defaultAddress = id;
  await donor.save();
  await audit.log({ req, action: 'donor.address.updated', entityType: 'Donor', entityId: donor._id, details: { addressId: id } });
  return entries(donor);
}

async function setDefault(req, id) {
  const donor = await loadDonor(req.user);
  if (id !== PROFILE && !donor.savedAddresses.id(id)) throw ApiError.notFound('Address not found');
  donor.defaultAddress = id;
  await donor.save();
  return entries(donor);
}

async function remove(req, id) {
  if (id === PROFILE) throw ApiError.badRequest('Your registered address cannot be removed');
  const donor = await loadDonor(req.user);
  const s = donor.savedAddresses.id(id);
  if (!s) throw ApiError.notFound('Address not found');
  s.deleteOne();
  if (donor.defaultAddress === id) donor.defaultAddress = PROFILE;
  await donor.save();
  await audit.log({ req, action: 'donor.address.removed', entityType: 'Donor', entityId: donor._id, details: { addressId: id } });
  return entries(donor);
}

/**
 * Snapshot of one of the donor's addresses for a pickup request. Taken from the
 * server's copy, so the client cannot submit an address it does not own.
 */
function snapshot(donor, id) {
  const e = entries(donor).find((x) => x._id === String(id));
  if (!e) throw ApiError.badRequest('Choose one of your saved addresses', [{ field: 'addressId', message: 'Unknown address' }]);
  return {
    source: e._id,
    label: e.label,
    contactPerson: e.contactPerson,
    contactNumber: e.contactNumber,
    houseNumber: e.houseNumber,
    street: e.street,
    barangay: e.barangay,
    city: e.city,
    landmark: e.landmark,
  };
}

module.exports = { PROFILE, list, add, update, setDefault, remove, snapshot, formatLine };
