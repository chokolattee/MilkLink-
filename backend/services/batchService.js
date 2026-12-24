// Milk batches: staff select whole Stage B donation records into a batch, then
// record pasteurization (Stage C), culture results and final approval (Stage D).
// MilkLink records each step; staff decide outcomes under the official protocol.
// No temperatures, durations, pooling or lab criteria are set here: staff enter
// the tests they ran and the machine readings, and the server only checks they
// are consistent. Batches are never created automatically.
//
// Traceability: donor -> donation -> batch -> processing records -> dispensing
// (Request.allocations). Every batch keeps all of its donations and donors.
const { MilkBatch, StorageUnit, Donation, Counter } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { withTransaction } = require('../utils/transaction');
const { applyScope, assertInScope } = require('../utils/scope');
const { nextStatus, batchPlanErrors, batchTotalMl, donorsOf } = require('../utils/batchRules');
const { donorRef } = require('../utils/donorPrivacy');
const audit = require('./auditService');
const env = require('../config/env');
const rules = require('../utils/workflowRules');
const donationStages = require('./donationStageService');

/**
 * Expiration of an approved batch. Shelf life in months comes from the
 * configured policy or from staff (approved protocol), counted from the
 * pasteurization date. A directly entered date is used only when no shelf
 * life is given. MilkLink never assumes a period.
 */
function batchExpiration(batch, input, now = new Date()) {
  const months = input.shelfLifeMonths || env.policies.pasteurizedShelfLifeMonths;
  const p = batch.processing.pasteurization || {};
  const basisDate = p.completedAt || p.date || now;
  if (months) {
    const expirationDate = rules.expirationFromShelfLife(basisDate, months);
    if (expirationDate <= now) throw ApiError.conflict('With this shelf life the batch is already expired. Check the shelf life and pasteurization date.');
    return { shelfLifeMonths: months, basisDate, expirationDate, source: 'Policy' };
  }
  if (input.expirationDate) return { shelfLifeMonths: null, basisDate, expirationDate: input.expirationDate, source: 'Entered' };
  throw ApiError.badRequest('Enter the shelf life in months from the approved storage policy', [{ field: 'shelfLifeMonths', message: 'Required' }]);
}

const DONOR_FIELDS = 'donorCode firstName middleName lastName';
const DONATION_FIELDS = 'donationCode donor collectionDate storageDate totalVolume volumeUnit totalVolumeMl milkStage inventoryState donationStage batch facility storageUnit';

/**
 * Why a donation cannot go into a new batch, or null when it can: Stage B
 * (donor Qualified and screening confirmed), in stock, not in any batch.
 * Pooling compatibility beyond this is a staff decision under the approved
 * procedure; MilkLink does not invent criteria.
 */
function donationProblem(d) {
  const code = d.donationCode;
  if (d.inventoryState !== 'InStock') return `${code} is ${d.inventoryState}`;
  if (d.batch) return `${code} is already assigned to a batch`;
  if (d.milkStage === 'RawAwaitingDonorScreening') return `${code}: donor screening is not confirmed yet (Stage A)`;
  if (d.milkStage !== 'RawForPasteurization') return `${code} is not raw milk awaiting pasteurization (Stage B)`;
  if (d.donationStage !== 'ScheduledForPasteurization') return `${code} is not waiting for pasteurization`;
  return null;
}

function donationRow(user, d) {
  const json = typeof d.toJSON === 'function' ? d.toJSON() : d;
  return { ...json, donor: donorRef(user, json.donor) };
}

/**
 * Donation records for the batch-selection screen. `assigned=false` (default)
 * lists Stage B donations free to select; `assigned=true` lists Stage B-D
 * donations already in a batch, so staff can tell them apart.
 */
async function eligibleDonations(req, query = {}) {
  const base = { inventoryState: 'InStock' };
  if (query.assigned === 'true') Object.assign(base, { batch: { $ne: null }, milkStage: { $in: ['RawForPasteurization', 'PasteurizedAwaitingCulture', 'PasteurizedForDispensing'] } });
  else Object.assign(base, { batch: null, milkStage: 'RawForPasteurization', donationStage: 'ScheduledForPasteurization' });
  if (query.donor) base.donor = query.donor;
  const rx = searchRegex(query.q);
  if (rx) base.donationCode = rx;
  const filter = applyScope(base, req.user, 'facility', 'facility');
  const items = await Donation.find(filter)
    .select(DONATION_FIELDS)
    .populate('donor', DONOR_FIELDS)
    .populate('batch', 'batchNumber status stage')
    .sort({ storageDate: 1 })
    .limit(500);
  return {
    maxBatchVolumeMl: env.policies.batchMaxVolumeMl,
    items: items.map((d) => ({ ...donationRow(req.user, d), eligible: !donationProblem(d), problem: donationProblem(d) })),
  };
}

async function list(req, query, pagination) {
  const filter = {};
  if (query.status) filter.status = query.status;
  if (query.stage) filter.stage = query.stage;
  if (query.donor) filter.donors = query.donor;
  if (query.storageUnit) filter.storageUnit = query.storageUnit;
  const rx = searchRegex(query.q);
  if (rx) {
    const donations = await Donation.find({ donationCode: rx }).select('_id').limit(200).lean();
    filter.$or = [{ batchNumber: rx }, { donations: { $in: donations.map((d) => d._id) } }];
  }
  const sort = sortFrom(query.sort, { batchNumber: 'batchNumber', createdAt: 'createdAt', status: 'status', totalVolumeMl: 'totalVolumeMl' }, { createdAt: -1 });
  const page = await paginate(MilkBatch, filter, pagination, {
    sort,
    select: '-statusHistory',
    populate: [
      { path: 'createdBy', select: 'fullName' },
      { path: 'donations', select: 'donationCode totalVolumeMl' },
      { path: 'donors', select: 'donorCode' },
    ],
  });
  const now = new Date();
  return {
    ...page,
    items: page.items.map((b) => {
      const json = typeof b.toJSON === 'function' ? b.toJSON() : b;
      const expirationDate = json.expiration && json.expiration.expirationDate;
      return {
        ...json,
        donationReferences: (json.donations || []).map((d) => d.donationCode),
        donorReferences: (json.donors || []).map((d) => d.donorCode),
        shelfLife: rules.shelfLife(expirationDate, env.policies.nearExpiryDays, now),
      };
    }),
  };
}

/** One batch with every donation, every donor, processing records and dispensing ledger. */
async function get(req, id) {
  const batch = await MilkBatch.findById(id)
    .populate('createdBy assignedStaff statusHistory.by processing.prePasteurization.recordedBy processing.pasteurization.recordedBy processing.postPasteurization.recordedBy processing.cooling.recordedBy processing.finalApproval.approvedBy', 'fullName')
    .populate({ path: 'donations', select: `${DONATION_FIELDS} movements`, populate: [{ path: 'donor', select: DONOR_FIELDS }, { path: 'movements.by', select: 'fullName' }] })
    .populate('donors', DONOR_FIELDS);
  if (!batch) throw ApiError.notFound('Batch not found');
  const json = batch.toJSON();
  const dates = batch.donations.map((d) => d.collectionDate).filter(Boolean).sort((a, b) => a - b);
  const { Request } = require('../models');
  const dispensing = await Request.find({ 'allocations.batch': batch._id })
    .select('requestNumber status allocations dispensing.releaseDate handover.handedOverAt')
    .lean();
  return {
    ...json,
    donations: json.donations.map((d) => ({ ...d, donor: donorRef(req.user, d.donor) })),
    donors: json.donors.map((d) => donorRef(req.user, d)),
    collectionDateFrom: dates[0] || null,
    collectionDateTo: dates[dates.length - 1] || null,
    shelfLife: rules.shelfLife(json.expiration && json.expiration.expirationDate, env.policies.nearExpiryDays, new Date()),
    // Dispensing records drawn from this batch (recipient names are not included here).
    dispensingRecords: dispensing.map((r) => ({
      requestNumber: r.requestNumber,
      status: r.status,
      quantityMl: r.allocations.filter((a) => String(a.batch) === String(batch._id)).reduce((s, a) => s + a.quantityMl, 0),
      dispensedAt: r.dispensing && r.dispensing.releaseDate,
      handedOverAt: r.handover && r.handover.handedOverAt,
    })),
  };
}

/**
 * Creates a Draft batch from the donations staff selected. In one transaction:
 * every donation is re-checked, the total is computed from the stored actual
 * volumes (never from the client), the batch gets a permanent reference and QR
 * token, and each donation is claimed atomically (batch: null -> this batch),
 * so a donation can never end up in two batches.
 */
async function create(req, { donationIds, notes }) {
  return withTransaction(async (session) => {
    const donations = await Donation.find({ _id: { $in: donationIds } }).select(DONATION_FIELDS).session(session);
    const byId = Object.fromEntries(donations.map((d) => [String(d._id), { volumeMl: d.totalVolumeMl, problem: donationProblem(d) }]));
    const { errors } = batchPlanErrors(donationIds, byId, env.policies.batchMaxVolumeMl);
    if (errors.length) throw ApiError.badRequest(errors.join('; '));
    for (const d of donations) assertInScope(req.user, 'facility', d.facility);

    const batchNumber = await Counter.next('BT', session);
    const totalVolumeMl = batchTotalMl(donations);
    const donors = donorsOf(donations);
    const ids = donations.map((d) => d._id);
    const now = new Date();
    const [batch] = await MilkBatch.create(
      [
        {
          batchNumber,
          donations: ids,
          donors,
          totalVolumeMl,
          assignedStaff: [req.user._id],
          status: 'Draft',
          stage: rules.BATCH_STAGE.Draft,
          notes,
          createdBy: req.user._id,
          statusHistory: [{ to: 'Draft', by: req.user._id, at: now, note: `${ids.length} donation(s), ${totalVolumeMl} mL` }],
        },
      ],
      { session }
    );

    // Atomic claim: only donations still unassigned, in stock and in Stage B.
    const claimed = await Donation.updateMany(
      { _id: { $in: ids }, batch: null, inventoryState: 'InStock', milkStage: 'RawForPasteurization' },
      {
        $set: { batch: batch._id },
        $addToSet: { assignedPersonnel: req.user._id },
        $push: { movements: { activity: 'AddedToBatch', at: now, by: req.user._id, fromStage: 'RawForPasteurization', toStage: 'RawForPasteurization', batch: batch._id, remarks: `Selected into batch ${batchNumber}` } },
      },
      { session }
    );
    if (claimed.modifiedCount !== ids.length) throw ApiError.conflict('One of these donations was just added to another batch. Refresh and choose again.');

    await audit.log({ req, action: 'batch.created', entityType: 'MilkBatch', entityId: batch._id, details: { batchNumber, donations: ids.length, donors: donors.length, totalVolumeMl }, session });
    for (const d of donations) {
      await audit.log({ req, action: 'donation.assigned_to_batch', entityType: 'Donation', entityId: d._id, details: { donationCode: d.donationCode, batchNumber }, session });
    }
    return batch;
  });
}

/** Deletes a Draft batch (not started); its donations stay in Stage B, free to select again. */
async function removeDraft(req, id) {
  return withTransaction(async (session) => {
    const batch = await MilkBatch.findById(id).session(session);
    if (!batch) throw ApiError.notFound('Batch not found');
    if (batch.status !== 'Draft') throw ApiError.conflict('Only Draft batches can be deleted. Batch membership is locked once processing starts.');
    await Donation.updateMany(
      { batch: batch._id },
      {
        $set: { batch: null },
        $push: { movements: { activity: 'RemovedFromBatch', at: new Date(), by: req.user._id, fromStage: 'RawForPasteurization', toStage: 'RawForPasteurization', batch: batch._id, remarks: `Batch ${batch.batchNumber} draft deleted` } },
      },
      { session }
    );
    await MilkBatch.deleteOne({ _id: batch._id }, { session });
    await audit.log({ req, action: 'batch.draft_deleted', entityType: 'MilkBatch', entityId: batch._id, details: { batchNumber: batch.batchNumber, donations: batch.donations.length }, session });
    return { deleted: true };
  });
}

/** Checks the fridge for the pasteurized batch: active, Pasteurized, in scope, with room. */
async function pasteurizedFridge(req, storageUnitId, volumeMl, session) {
  const unit = await StorageUnit.findOneAndUpdate({ _id: storageUnitId }, { $set: { lastReceivedAt: new Date() } }, { returnDocument: 'after', session });
  if (!unit || !unit.active) throw ApiError.badRequest('Choose an active Pasteurized fridge for the batch');
  if (unit.storageType !== 'Pasteurized') throw ApiError.badRequest(`${unit.code} is an Unpasteurized fridge. Pasteurized milk goes into a Pasteurized fridge.`);
  assertInScope(req.user, 'facility', unit.facility);
  if (unit.capacityMl != null) {
    const occupied = (await require('./storageUnitService').occupiedByCode([unit.code], session))[unit.code] || 0;
    if (volumeMl > unit.capacityMl - occupied) {
      throw ApiError.conflict(`${unit.code} has ${Math.max(unit.capacityMl - occupied, 0)} mL free; this batch needs ${volumeMl} mL. Choose another fridge.`);
    }
  }
  return unit;
}

/**
 * Advances a batch one step. Each step records its processing data, moves the
 * batch to the stage of its new status (BATCH_STAGE) and moves every donation
 * in it to the same Stage A-D. Rejection discards the batch's milk.
 */
async function advance(req, id, step, outcome, input = {}) {
  return withTransaction(async (session) => {
    const batch = await MilkBatch.findById(id).session(session);
    if (!batch) throw ApiError.notFound('Batch not found');
    const { next, error } = nextStatus(batch.status, step, outcome);
    if (error) throw ApiError.conflict(error);

    let fridge = null;
    if (step === 'pasteurization' && outcome === 'Completed') {
      if (!input.storageUnitId) throw ApiError.badRequest('Choose the Pasteurized fridge for the batch', [{ field: 'storageUnitId', message: 'Required' }]);
      fridge = await pasteurizedFridge(req, input.storageUnitId, batch.totalVolumeMl, session);
    }

    const now = new Date();
    const record = { date: input.date || now, notes: input.notes, recordedBy: req.user._id };
    const p = batch.processing;
    switch (step) {
      case 'start':
        batch.processingStatus = 'InProgress';
        break;
      case 'pre':
        p.prePasteurization = { ...record, result: outcome, tests: input.tests };
        if (outcome === 'Failed') batch.labStatus = 'Failed';
        break;
      case 'pasteurization':
        p.pasteurization = {
          ...record,
          status: outcome,
          machine: input.machine,
          startedAt: input.startedAt,
          completedAt: input.completedAt || (outcome === 'Completed' ? now : undefined),
          parameters: { temperatureC: input.temperatureC, holdMinutes: input.holdMinutes },
        };
        if (fridge) {
          batch.facility = fridge.facility;
          batch.storageUnit = fridge.code;
        }
        break;
      case 'post':
        p.postPasteurization = { ...record, result: outcome, tests: input.tests };
        batch.labStatus = outcome;
        break;
      case 'cooling':
        p.cooling = { ...record, status: outcome };
        if (outcome === 'Completed') batch.processingStatus = 'Completed';
        break;
      case 'approval':
        // The status machine already blocks skipped steps; this re-checks the stored records.
        if (outcome === 'Approved') {
          const missing = [
            p.prePasteurization.result !== 'Passed' && 'pre-pasteurization test',
            p.pasteurization.status !== 'Completed' && 'pasteurization',
            p.postPasteurization.result !== 'Passed' && 'culture (post-pasteurization) test',
            p.cooling.status !== 'Completed' && 'cooling',
          ].filter(Boolean);
          if (missing.length) throw ApiError.conflict(`Cannot approve: ${missing.join(', ')} not completed and passed`);
        }
        p.finalApproval = { status: outcome, approvedBy: req.user._id, approvedAt: now, notes: input.notes };
        if (outcome === 'Approved') {
          batch.expiration = batchExpiration(batch, input, now);
          // Stage D: the whole pooled volume becomes available for dispensing.
          batch.availableVolumeMl = batch.totalVolumeMl;
        }
        batch.approvalStatus = outcome;
        break;
      default:
        break;
    }
    if (outcome === 'Failed') batch.processingStatus = 'Failed';
    if (!batch.assignedStaff.some((s) => String(s) === String(req.user._id))) batch.assignedStaff.push(req.user._id);
    const from = batch.status;
    const fromStage = batch.stage;
    batch.statusHistory.push({ from, to: next, by: req.user._id, note: input.notes });
    batch.status = next;
    batch.stage = rules.BATCH_STAGE[next];
    if (next === 'Rejected') batch.discardedVolumeMl = batch.totalVolumeMl;
    await batch.save({ session });

    // Every donation follows its batch through the stages.
    const remarks = `Batch ${batch.batchNumber}: ${next}`;
    if (next === 'Rejected') {
      // Approved handling for rejected milk: the batch's donations are discarded with the reason.
      await donationStages.closeInventory(batch.donations, 'Discarded', req.user._id, `${remarks} at ${step}${input.notes ? `: ${input.notes}` : ''}`, session, batch._id);
    } else if (batch.stage !== fromStage) {
      const activity = batch.stage === 'PasteurizedAwaitingCulture' ? 'Pasteurized' : batch.stage === 'PasteurizedForDispensing' ? 'Released' : 'StageChanged';
      const extra = fridge ? { facility: fridge.facility, storageUnit: fridge.code } : {};
      await donationStages.setMilkStage(batch.donations, batch.stage, req.user._id, remarks, session, { activity, batch: batch._id, extra, location: fridge ? `${fridge.facility} / ${fridge.code}` : undefined });
    }
    await donationStages.setStage(batch.donations, rules.BATCH_DONATION_STAGE[next], req.user._id, remarks, session);

    await audit.log({
      req,
      action: `batch.${step}`,
      entityType: 'MilkBatch',
      entityId: batch._id,
      details: { batchNumber: batch.batchNumber, outcome, from, status: next, stage: batch.stage, ...(next === 'Approved' ? { expiration: batch.expiration } : {}) },
      session,
    });
    return batch;
  });
}

module.exports = { batchExpiration, donationProblem, eligibleDonations, list, get, create, removeDraft, advance };
