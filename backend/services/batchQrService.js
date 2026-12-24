// Donation and milk batch QR codes.
//
// A donation QR holds only "milklink:donation:<token>" and a batch QR only
// "milklink:batch:<token>": random 192-bit tokens set once when the record is
// created (models/Donation.js, models/MilkBatch.js). They never contain the
// database id, reference number, donor details or laboratory results, and
// they are never access credentials. Scanning shows nothing by itself: staff
// resolve the token through an authenticated request, the server checks the
// permission, and every scan is audited. Donor names appear only per
// utils/donorPrivacy; personal details only through the separate, audited
// "View Personal Information" request (qrService.personalInfo).
// Tokens stay the same through every processing and storage change.
const crypto = require('crypto');
const { MilkBatch, Donation } = require('../models');
const ApiError = require('../utils/ApiError');
const { donorRef } = require('../utils/donorPrivacy');
const audit = require('./auditService');
const env = require('../config/env');
const rules = require('../utils/workflowRules');

const QR_PREFIX = 'milklink:batch:';
const DONATION_PREFIX = 'milklink:donation:';
const TOKEN_RE = /^[A-Za-z0-9_-]{32}$/;

/** Accepts a payload with the given prefix (or a bare token); returns the token or null. */
function parseWith(prefix, raw) {
  const value = String(raw || '').trim();
  if (!value.startsWith(prefix)) return TOKEN_RE.test(value) ? value : null;
  const token = value.slice(prefix.length);
  return TOKEN_RE.test(token) ? token : null;
}
const parsePayload = (raw) => parseWith(QR_PREFIX, raw);

/**
 * Token of a record. Records created before QR codes existed get one here,
 * set only when missing, so an existing code is never replaced.
 */
async function tokenOf(Model, id, label, fields) {
  const doc = await Model.findById(id).select(`+qrToken qrTokenIssuedAt ${fields}`);
  if (!doc) throw ApiError.notFound(`${label} not found`);
  if (doc.qrToken) return { doc, token: doc.qrToken, issuedAt: doc.qrTokenIssuedAt };
  for (let attempt = 0; attempt < 3; attempt += 1) {
    const token = crypto.randomBytes(24).toString('base64url');
    try {
      const now = new Date();
      const r = await Model.updateOne({ _id: doc._id, qrToken: null }, { $set: { qrToken: token, qrTokenIssuedAt: now } });
      if (r.modifiedCount === 1) return { doc, token, issuedAt: now };
      // Another request issued it first: use that one.
      const again = await Model.findById(doc._id).select('+qrToken qrTokenIssuedAt');
      return { doc, token: again.qrToken, issuedAt: again.qrTokenIssuedAt };
    } catch (err) {
      if (!(err && err.code === 11000)) throw err;
    }
  }
  throw new ApiError(500, 'QR_TOKEN_FAILED', 'Could not create a QR code. Try again.');
}

/** QR payload for one batch (batch details page and printed label). */
async function getForBatch(req, batchId) {
  const { doc, token, issuedAt } = await tokenOf(MilkBatch, batchId, 'Batch', 'batchNumber');
  await audit.log({ req, action: 'batch.qr_viewed', entityType: 'MilkBatch', entityId: doc._id });
  return { payload: `${QR_PREFIX}${token}`, batchNumber: doc.batchNumber, issuedAt };
}

/** QR payload for one donation (inventory row and printed label). */
async function getForDonation(req, donationId) {
  const { doc, token, issuedAt } = await tokenOf(Donation, donationId, 'Donation', 'donationCode');
  await audit.log({ req, action: 'donation.qr_viewed', entityType: 'Donation', entityId: doc._id });
  return { payload: `${DONATION_PREFIX}${token}`, donationCode: doc.donationCode, issuedAt };
}

/**
 * Staff scan of a batch: reference, total volume, number of donations, every
 * donation and donor reference, processing status. Requires batches:view (route).
 */
async function resolve(req, rawPayload) {
  const token = parsePayload(rawPayload);
  const notFound = () => ApiError.notFound('No milk batch found for this QR code');
  if (!token) throw notFound();
  const batch = await MilkBatch.findOne({ qrToken: token }).select(
    'batchNumber status stage labStatus processingStatus approvalStatus totalVolumeMl availableVolumeMl donationCount donations processing.prePasteurization.result processing.postPasteurization.result processing.pasteurization.status processing.pasteurization.completedAt processing.finalApproval.status expiration createdAt'
  );
  if (!batch) {
    await audit.log({ req, action: 'batch.qr_scan_failed', entityType: 'MilkBatch', details: { reason: 'unknown' } });
    throw notFound();
  }
  const donations = await Donation.find({ _id: { $in: batch.donations } })
    .select('donationCode collectionDate totalVolumeMl donor')
    .populate('donor', 'donorCode firstName lastName')
    .lean();
  const dates = donations.map((d) => d.collectionDate).filter(Boolean).sort((a, b) => a - b);
  const expirationDate = batch.expiration && batch.expiration.expirationDate;
  const donors = new Map();
  for (const d of donations) if (d.donor) donors.set(String(d.donor._id), donorRef(req.user, d.donor));
  await audit.log({ req, action: 'batch.qr_scanned', entityType: 'MilkBatch', entityId: batch._id, details: { batchNumber: batch.batchNumber } });
  return {
    kind: 'batch',
    id: batch._id,
    batchNumber: batch.batchNumber,
    totalVolumeMl: batch.totalVolumeMl,
    availableVolumeMl: batch.availableVolumeMl,
    volumeUnit: 'mL',
    donationCount: donations.length,
    donations: donations.map((d) => ({ id: d._id, donationCode: d.donationCode, totalVolumeMl: d.totalVolumeMl, donorCode: d.donor && d.donor.donorCode, donorId: d.donor && d.donor._id })),
    donors: [...donors.values()],
    donorReferences: [...donors.values()].map((d) => d.donorCode),
    donationCodes: donations.map((d) => d.donationCode),
    collectionDateFrom: dates[0] || null,
    collectionDateTo: dates[dates.length - 1] || null,
    status: batch.status,
    milkStage: batch.stage,
    labStatus: batch.labStatus,
    prePasteurizationResult: batch.processing && batch.processing.prePasteurization && batch.processing.prePasteurization.result,
    postPasteurizationResult: batch.processing && batch.processing.postPasteurization && batch.processing.postPasteurization.result,
    pasteurizationStatus: batch.processing && batch.processing.pasteurization && batch.processing.pasteurization.status,
    approvalStatus: batch.approvalStatus,
    expirationDate: expirationDate || null,
    shelfLife: rules.shelfLife(expirationDate, env.policies.nearExpiryDays, new Date()),
  };
}

/**
 * Staff scan of a donation: reference, actual collected volume and unit,
 * collection date, current stage, batch and donor reference. Requires
 * donations:view (route).
 */
async function resolveDonation(req, rawPayload) {
  const token = parseWith(DONATION_PREFIX, rawPayload);
  const notFound = () => ApiError.notFound('No donation found for this QR code');
  if (!token) throw notFound();
  const d = await Donation.findOne({ qrToken: token })
    .select('donationCode collectionDate totalVolume volumeUnit totalVolumeMl milkStage inventoryState donationStage storageUnit facility batch donor')
    .populate('donor', 'donorCode firstName lastName')
    .populate('batch', 'batchNumber status stage')
    .lean();
  if (!d) {
    await audit.log({ req, action: 'donation.qr_scan_failed', entityType: 'Donation', details: { reason: 'unknown' } });
    throw notFound();
  }
  await audit.log({ req, action: 'donation.qr_scanned', entityType: 'Donation', entityId: d._id, details: { donationCode: d.donationCode } });
  return {
    kind: 'donation',
    id: d._id,
    donationCode: d.donationCode,
    totalVolume: d.totalVolume,
    volumeUnit: d.volumeUnit,
    totalVolumeMl: d.totalVolumeMl,
    collectionDate: d.collectionDate,
    milkStage: d.milkStage,
    inventoryState: d.inventoryState,
    storageUnit: d.storageUnit,
    batch: d.batch ? { id: d.batch._id, batchNumber: d.batch.batchNumber, status: d.batch.status } : null,
    donor: donorRef(req.user, d.donor),
  };
}

module.exports = { QR_PREFIX, DONATION_PREFIX, parsePayload, getForBatch, getForDonation, resolve, resolveDonation };
