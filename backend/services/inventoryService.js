// Milk inventory by Stage A-D. The donation record is the inventory unit: one
// donation = one total-volume record, with no bag or bottle records. From
// pasteurization on, the donations' pooled milk is held and dispensed through
// their batch (batchService); its stage follows the batch.
//
// Stages change only through the donor screening decision and the batch steps.
// The one manual action is discarding raw milk that cannot go on.
const { Donation, MilkBatch } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { applyScope, assertInScope } = require('../utils/scope');
const { withTransaction } = require('../utils/transaction');
const env = require('../config/env');
const { statuses } = require('../config/contracts');
const rules = require('../utils/workflowRules');
const { redactDonor } = require('../utils/donorPrivacy');
const audit = require('./auditService');
const donationStages = require('./donationStageService');

const DONOR_FIELDS = 'donorCode firstName middleName lastName';
const BATCH_FIELDS = 'batchNumber status stage approvalStatus labStatus expiration';

function annotate(req, item, now = new Date()) {
  const json = typeof item.toJSON === 'function' ? item.toJSON() : item;
  redactDonor(req.user, json);
  return { ...json, shelfLife: rules.shelfLife(json.rawExpirationDate, env.policies.nearExpiryDays, now) };
}

/** Approved, unexpired stage D batches with unreserved volume: the only dispensable milk. */
function dispensableBatchFilter(now = new Date()) {
  return {
    status: 'Approved',
    stage: 'PasteurizedForDispensing',
    availableVolumeMl: { $gt: 0 },
    $or: [{ 'expiration.expirationDate': null }, { 'expiration.expirationDate': { $gt: now } }],
  };
}

async function dispensableMl(session = null, now = new Date()) {
  const agg = MilkBatch.aggregate([{ $match: dispensableBatchFilter(now) }, { $group: { _id: null, ml: { $sum: '$availableVolumeMl' } } }]);
  if (session) agg.session(session);
  const [row] = await agg;
  return row ? row.ml : 0;
}

/**
 * Donation inventory list. Filters: stage, state, storage, donor, batch
 * reference, assigned/unassigned, and a search over donation code, donor code
 * and batch number.
 */
async function list(req, query, pagination) {
  const filter = {};
  if (query.stage) filter.milkStage = query.stage;
  filter.inventoryState = query.state || 'InStock';
  for (const k of ['facility', 'storageUnit', 'donor', 'batch']) if (query[k]) filter[k] = query[k];
  if (query.assigned === 'true') filter.batch = { $ne: null };
  if (query.assigned === 'false') filter.batch = null;
  const rx = searchRegex(query.q);
  if (rx) {
    const { Donor } = require('../models');
    const [donors, batches] = await Promise.all([
      Donor.find({ donorCode: rx }).select('_id').limit(200).lean(),
      MilkBatch.find({ batchNumber: rx }).select('_id').limit(200).lean(),
    ]);
    filter.$or = [{ donationCode: rx }, { donor: { $in: donors.map((d) => d._id) } }, { batch: { $in: batches.map((b) => b._id) } }];
  }
  applyScope(filter, req.user, 'facility', 'facility');
  const page = await paginate(Donation, filter, pagination, {
    sort: sortFrom(
      query.sort,
      {
        donationCode: 'donationCode', collectionDate: 'collectionDate', storageDate: 'storageDate', totalVolumeMl: 'totalVolumeMl',
        stage: 'milkStage', storageUnit: 'storageUnit', rawExpirationDate: 'rawExpirationDate',
      },
      { storageDate: -1 }
    ),
    select: '-movements -stageHistory -collectionDetails.notes',
    populate: [
      { path: 'donor', select: DONOR_FIELDS },
      { path: 'batch', select: BATCH_FIELDS },
    ],
  });
  const now = new Date();
  return { ...page, items: page.items.map((i) => annotate(req, i, now)) };
}

/**
 * Volume per Stage A-D. Every donation counts once, by its actual collected
 * volume; stage D also reports the batch ledger (available, reserved,
 * dispensed). Batch volume is never added to donation volume.
 */
async function stages(req) {
  const now = new Date();
  const near = new Date(now.getTime() + env.policies.nearExpiryDays * 86400000);
  const scope = applyScope({ inventoryState: 'InStock' }, req.user, 'facility', 'facility');
  const rows = await Donation.aggregate([
    { $match: { ...scope, milkStage: { $in: statuses.milkStages } } },
    { $group: { _id: '$milkStage', donations: { $sum: 1 }, volumeMl: { $sum: '$totalVolumeMl' } } },
  ]);
  const by = Object.fromEntries(rows.map((r) => [r._id, r]));
  const batchSum = async (extra) => {
    const [r] = await MilkBatch.aggregate([
      { $match: { status: 'Approved', stage: 'PasteurizedForDispensing', ...extra } },
      { $group: { _id: null, batches: { $sum: 1 }, availableMl: { $sum: '$availableVolumeMl' }, reservedMl: { $sum: '$reservedVolumeMl' } } },
    ]);
    return { batches: r ? r.batches : 0, volumeMl: r ? r.availableMl : 0, reservedMl: r ? r.reservedMl : 0 };
  };
  const result = [];
  for (const stage of statuses.milkStages) {
    const entry = { stage, donations: by[stage] ? by[stage].donations : 0, volumeMl: by[stage] ? by[stage].volumeMl : 0 };
    if (stage === 'PasteurizedForDispensing') {
      entry.expired = await batchSum({ 'expiration.expirationDate': { $ne: null, $lte: now } });
      entry.nearExpiration = await batchSum({ 'expiration.expirationDate': { $gt: now, $lte: near } });
      entry.dispensable = await batchSum({ availableVolumeMl: { $gt: 0 }, $or: [{ 'expiration.expirationDate': null }, { 'expiration.expirationDate': { $gt: now } }] });
    }
    result.push(entry);
  }
  return { stages: result, nearExpiryDays: env.policies.nearExpiryDays };
}

/** One donation inventory record with its movement history and batch. */
async function get(req, id) {
  const item = await Donation.findById(id)
    .select('-stageHistory')
    .populate('donor', DONOR_FIELDS)
    .populate('batch', `${BATCH_FIELDS} totalVolumeMl donationCount`)
    .populate('movements.by assignedPersonnel', 'fullName');
  if (!item) throw ApiError.notFound('Donation not found');
  assertInScope(req.user, 'facility', item.facility);
  return annotate(req, item);
}

/**
 * Discards a raw donation that cannot go on (deferred or disqualified donor,
 * expired raw milk), with a reason. Only raw milk in stock and not in a batch;
 * batch milk is discarded by rejecting the batch. The donation becomes Rejected.
 */
async function discard(req, id, { reason }) {
  return withTransaction(async (session) => {
    const d = await Donation.findById(id).session(session);
    if (!d) throw ApiError.notFound('Donation not found');
    assertInScope(req.user, 'facility', d.facility);
    if (d.inventoryState !== 'InStock') throw ApiError.conflict(`This donation is already ${d.inventoryState}`);
    if (d.batch) throw ApiError.conflict('This donation is in a batch. Delete the Draft batch or reject the batch instead.');
    if (!['RawAwaitingDonorScreening', 'RawForPasteurization'].includes(d.milkStage)) throw ApiError.conflict('Only raw milk can be discarded here');
    await donationStages.closeInventory([d._id], 'Discarded', req.user._id, reason, session);
    await donationStages.setStage([d._id], 'Rejected', req.user._id, `Milk discarded: ${reason}`, session);
    await audit.log({ req, action: 'inventory.discarded', entityType: 'Donation', entityId: d._id, details: { donationCode: d.donationCode, stage: d.milkStage, volumeMl: d.totalVolumeMl }, session });
    return { discarded: true, donationCode: d.donationCode };
  });
}

module.exports = { list, get, stages, discard, dispensableBatchFilter, dispensableMl };
