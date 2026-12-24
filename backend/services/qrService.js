// Profile QR codes: the donor ID card and recipient accounts.
//
// The QR code holds only "milklink:profile:<token>": a random 192-bit token,
// never a database id, name, phone number, address or medical data. Donor
// tokens live on the Donor profile (every donor has one, with or without an
// account); recipient tokens on the recipient's User account. A QR code is
// never an access credential: scanning it shows nothing by itself. Staff
// resolve the token through an authenticated request and the server checks
// their permission. Resolving gives the ID-card summary only (donor reference
// and initials); personal information is returned only by the separate,
// audited "View Personal Information" request (personalInfo).
const crypto = require('crypto');
const { User, Donor, Recipient } = require('../models');
const ApiError = require('../utils/ApiError');
const { hasPermission, isDonorAccount, isRecipientAccount } = require('../utils/permissions');
const { maskName } = require('../utils/workflowRules');
const audit = require('./auditService');

const QR_PREFIX = 'milklink:profile:';
const TOKEN_RE = /^[A-Za-z0-9_-]{32}$/;

const newToken = () => crypto.randomBytes(24).toString('base64url'); // 32 characters

/** Accepts the full QR payload or the bare token; returns the token or null. */
function parsePayload(raw) {
  const value = String(raw || '').trim();
  const token = value.startsWith(QR_PREFIX) ? value.slice(QR_PREFIX.length) : value;
  return TOKEN_RE.test(token) ? token : null;
}

/**
 * Fills a missing token on one record, never overwriting one: the filter
 * requires `qrToken: null`. If two requests race, both return the stored one.
 */
async function issueMissing(Model, id) {
  for (let attempt = 0; attempt < 3; attempt += 1) {
    try {
      await Model.updateOne({ _id: id, qrToken: null }, { $set: { qrToken: newToken(), qrTokenIssuedAt: new Date() } });
      const stored = await Model.findById(id).select('+qrToken qrTokenIssuedAt');
      if (stored && stored.qrToken) return stored;
    } catch (err) {
      if (!(err && err.code === 11000)) throw err; // practically impossible token clash: try again
    }
  }
  throw new ApiError(500, 'QR_TOKEN_FAILED', 'Could not create a QR code. Try again.');
}

async function donorToken(donorId) {
  const donor = await Donor.findById(donorId).select('+qrToken qrTokenIssuedAt donorCode firstName lastName user archivedAt');
  if (!donor) throw ApiError.notFound('Donor not found');
  if (donor.qrToken) return donor;
  // A donor whose account already carries a profile QR keeps that same code.
  const owner = donor.user ? await User.findById(donor.user).select('+qrToken qrTokenIssuedAt') : null;
  if (owner && owner.qrToken) {
    await Donor.updateOne({ _id: donor._id, qrToken: null }, { $set: { qrToken: owner.qrToken, qrTokenIssuedAt: owner.qrTokenIssuedAt || new Date() } });
    const stored = await Donor.findById(donor._id).select('+qrToken qrTokenIssuedAt donorCode firstName lastName user archivedAt');
    if (stored.qrToken) return stored;
  }
  const filled = await issueMissing(Donor, donor._id);
  return Object.assign(donor, { qrToken: filled.qrToken, qrTokenIssuedAt: filled.qrTokenIssuedAt });
}

/** Linked account photo for the ID card: a short-lived link, only for donors:view. */
async function cardPhoto(req, donor) {
  if (!hasPermission(req.user, 'donors:view') || !donor.user) return null;
  const owner = await User.findById(donor.user).select('profileImage');
  if (!owner || !owner.profileImage) return null;
  const files = require('./fileAccessService');
  try {
    const file = await files.getAccessibleFile(req.user, owner.profileImage);
    const link = await files.issueLink(file, { req });
    return { url: link.url, expiresAt: link.expiresAt };
  } catch {
    return null;
  }
}

/** Default (masked) ID-card face. Names appear only as initials unless donors:view. */
function cardFace(user, donor) {
  const face = { donorCode: donor.donorCode, maskedName: maskName(donor.firstName, donor.lastName), archived: Boolean(donor.archivedAt) };
  if (user && hasPermission(user, 'donors:view')) face.displayName = [donor.firstName, donor.lastName].filter(Boolean).join(' ');
  return face;
}

/**
 * The signed-in donor's or recipient's own QR payload. The token never
 * changes; the QR image is drawn from it on every request, so a lost or
 * deleted image is recovered as the same code, never a new one.
 */
async function getMine(user) {
  if (isDonorAccount(user)) {
    const donor = await donorToken(user.donor);
    return { payload: `${QR_PREFIX}${donor.qrToken}`, issuedAt: donor.qrTokenIssuedAt, card: { donorCode: donor.donorCode, displayName: [donor.firstName, donor.lastName].join(' ') } };
  }
  if (!isRecipientAccount(user)) throw ApiError.forbidden('Profile QR codes are available to donor and recipient accounts only');
  let current = await User.findById(user._id).select('+qrToken qrTokenIssuedAt');
  if (!current || !current.qrToken) current = await issueMissing(User, user._id);
  return { payload: `${QR_PREFIX}${current.qrToken}`, issuedAt: current.qrTokenIssuedAt };
}

/** Staff view of a donor's ID card: permanent QR plus the masked face (donors:view, checked by the route). */
async function getForDonor(req, donorId) {
  const donor = await donorToken(donorId);
  await audit.log({ req, action: 'profile.qr_viewed', entityType: 'Donor', entityId: donor._id });
  return {
    payload: `${QR_PREFIX}${donor.qrToken}`,
    issuedAt: donor.qrTokenIssuedAt,
    card: { ...cardFace(req.user, donor), photo: await cardPhoto(req, donor) },
  };
}

/** Staff view of a recipient's QR code. Profiles without an account have no code. */
async function getForRecipient(req, profileId) {
  const owner = await User.findOne({ recipient: profileId }).select('+qrToken qrTokenIssuedAt donor recipient role');
  if (!owner || !isRecipientAccount(owner)) throw ApiError.notFound('This recipient has no MilkLink account, so there is no QR code');
  const current = owner.qrToken ? owner : await issueMissing(User, owner._id);
  await audit.log({ req, action: 'profile.qr_viewed', entityType: 'Recipient', entityId: profileId });
  return { payload: `${QR_PREFIX}${current.qrToken}`, issuedAt: current.qrTokenIssuedAt };
}

/**
 * Profile QR codes are permanent: there is no replace or regenerate. Kept as
 * an explicit, audited rejection so older app versions get a clear answer.
 */
async function rejectRegenerate(req) {
  await audit.log({ req, action: 'profile.qr_replace_rejected', entityType: 'User', entityId: req.user._id });
  throw new ApiError(409, 'QR_PERMANENT', 'A QR code is permanent and cannot be replaced, changed or reassigned');
}

/**
 * Staff scan. A donor code resolves to the ID-card face only (donor reference,
 * initials, status); personal details need personalInfo. Unknown tokens and
 * missing permission look the same (404), so a scan never reveals whether a
 * token exists. Every scan is audited.
 */
async function resolve(req, rawPayload) {
  const token = parsePayload(rawPayload);
  const notFound = () => ApiError.notFound('No profile found for this QR code');
  if (!token) throw notFound();

  let donor = await Donor.findOne({ qrToken: token }).select('donorCode firstName lastName eligibilityStatus verificationStatus archivedAt user');
  let owner = null;
  if (!donor) {
    owner = await User.findOne({ qrToken: token }).select('donor recipient role accountStatus');
    if (owner && isDonorAccount(owner)) donor = await Donor.findById(owner.donor).select('donorCode firstName lastName eligibilityStatus verificationStatus archivedAt user');
  }
  if (!donor && !owner) {
    await audit.log({ req, action: 'profile.qr_scan_failed', entityType: 'User', details: { reason: 'unknown' } });
    throw notFound();
  }

  if (donor) {
    if (!hasPermission(req.user, 'donors:view')) {
      await audit.log({ req, action: 'profile.qr_scan_denied', entityType: 'Donor', entityId: donor._id });
      throw notFound();
    }
    await audit.log({ req, action: 'profile.qr_scanned', entityType: 'Donor', entityId: donor._id, details: { donorCode: donor.donorCode } });
    return {
      kind: 'donor',
      id: donor._id,
      code: donor.donorCode,
      ...cardFace(req.user, donor),
      status: donor.eligibilityStatus,
      verificationStatus: donor.verificationStatus,
      photo: await cardPhoto(req, donor),
      // Personal information is hidden until requested (POST /qr/donors/:id/personal-info).
      personalInfoAvailable: true,
    };
  }
  if (isRecipientAccount(owner) && hasPermission(req.user, 'recipients:view')) {
    const recipient = await Recipient.findById(owner.recipient).select('recipientCode guardian.firstName guardian.middleName guardian.lastName child.name status archivedAt');
    if (!recipient) throw notFound();
    await audit.log({ req, action: 'profile.qr_scanned', entityType: 'Recipient', entityId: recipient._id });
    return {
      kind: 'recipient',
      id: recipient._id,
      code: recipient.recipientCode,
      name: recipient.guardianFullName,
      childName: recipient.child && recipient.child.name,
      status: recipient.status,
      accountStatus: owner.accountStatus,
      archived: Boolean(recipient.archivedAt),
    };
  }
  await audit.log({ req, action: 'profile.qr_scan_denied', entityType: 'User', entityId: owner._id });
  throw notFound();
}

/**
 * "View Personal Information": the donor's permitted personal details, only
 * on explicit request (POST, never in a URL), only with donors:view, and
 * always audited. No medical attachments or screening notes are included.
 */
async function personalInfo(req, donorId) {
  if (!hasPermission(req.user, 'donors:view')) throw ApiError.notFound('Donor not found');
  const donor = await Donor.findById(donorId).select('donorCode firstName middleName lastName dateOfBirth contactNumber email address donorType eligibilityStatus verificationStatus children.name children.dateOfBirth archivedAt');
  if (!donor) throw ApiError.notFound('Donor not found');
  await audit.log({ req, action: 'donor.personal_info_viewed', entityType: 'Donor', entityId: donor._id, details: { donorCode: donor.donorCode } });
  return {
    donorCode: donor.donorCode,
    fullName: donor.fullName,
    dateOfBirth: donor.dateOfBirth,
    age: donor.age,
    contactNumber: donor.contactNumber,
    email: donor.email,
    address: donor.address,
    donorType: donor.donorType,
    eligibilityStatus: donor.eligibilityStatus,
    verificationStatus: donor.verificationStatus,
    children: (donor.children || []).map((c) => ({ name: c.name, dateOfBirth: c.dateOfBirth })),
    archived: Boolean(donor.archivedAt),
  };
}

module.exports = { QR_PREFIX, parsePayload, getMine, getForDonor, getForRecipient, rejectRegenerate, resolve, personalInfo };
