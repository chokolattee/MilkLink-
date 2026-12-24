// Donor identity in inventory, batch and QR responses.
//
// Every response carries the donor reference (donor code) so staff can always
// identify the mother behind a donation. The donor's name is included only for
// accounts allowed to view donor records (donors:view); everyone else sees
// initials. Contact details, address and medical data are never included here:
// they are released only through the explicit, audited "View Personal
// Information" request (qrService.personalInfo).
const { hasPermission } = require('./permissions');
const { maskName } = require('./workflowRules');

const canSeeDonorNames = (user) => hasPermission(user, 'donors:view');

/** { _id, donorCode, name?, maskedName } for a populated donor (or null). */
function donorRef(user, donor) {
  if (!donor || typeof donor !== 'object' || !donor.donorCode) return donor || null;
  const out = { _id: donor._id, donorCode: donor.donorCode, maskedName: maskName(donor.firstName, donor.lastName) };
  if (canSeeDonorNames(user)) {
    out.firstName = donor.firstName;
    out.lastName = donor.lastName;
    if (donor.middleName != null) out.middleName = donor.middleName;
  }
  return out;
}

/** Replaces `json.donor` (populated) with donorRef. Returns json. */
function redactDonor(user, json) {
  if (json && json.donor) json.donor = donorRef(user, json.donor);
  return json;
}

module.exports = { canSeeDonorNames, donorRef, redactDonor };
