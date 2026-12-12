// Phase 6: pasteurization batches from cleared raw bags to released bottles.
// MilkLink records each stage; staff decide outcomes under the official protocol.
// No temperatures, durations or lab criteria are set here: staff enter the tests
// they ran and the machine readings, and the server only checks they are consistent.
const { MilkBatch, Inventory, StorageUnit, Counter } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { withTransaction } = require('../utils/transaction');
const { applyScope, assertInScope } = require('../utils/scope');
const { nextStatus, bottlePlanErrors, MAX_BOTTLES, MAX_BOTTLE_ML } = require('../utils/batchRules');
const audit = require('./auditService');

const BAG_POPULATE = { path: 'donation', select: 'donationCode screeningStatus' };

function bagEligibility(item) {
  if (item.unitType !== 'Bag') return 'only raw bags can be batched';
  if (item.status !== 'AwaitingPasteurization') return `${item.bagCode} is ${item.status}, not AwaitingPasteurization`;
  if (item.pendingTransfer) return `${item.bagCode} has a pending transfer`;
  if (!item.donation || item.donation.screeningStatus !== 'Cleared') return `${item.bagCode}: donor screening is not Cleared`;
  return null;
}

/** Raw bags ready for a batch, in the user's facilities. */
async function eligibleBags(req) {
  const filter = applyScope({ unitType: 'Bag', status: 'AwaitingPasteurization', pendingTransfer: null }, req.user, 'facility', 'facility');
  const items = await Inventory.find(filter).select('-movements').populate(BAG_POPULATE).sort({ storageDate: 1 }).limit(500);
  return items.filter((i) => !bagEligibility(i));
}

async function list(req, query, pagination) {
  const filter = {};
  if (query.status) filter.status = query.status;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ batchNumber: rx }, { 'bottles.bags.bagCode': rx }];
  const sort = sortFrom(query.sort, { batchNumber: 'batchNumber', createdAt: 'createdAt', status: 'status', totalVolumeMl: 'totalVolumeMl' }, { createdAt: -1 });
  return paginate(MilkBatch, filter, pagination, { sort, select: '-bottles.bags -statusHistory', populate: { path: 'createdBy', select: 'fullName' } });
}

async function get(id) {
  const batch = await MilkBatch.findById(id)
    .populate('createdBy statusHistory.by processing.prePasteurization.recordedBy processing.pasteurization.recordedBy processing.postPasteurization.recordedBy processing.cooling.recordedBy processing.finalApproval.approvedBy', 'fullName')
    .populate({
      path: 'donations',
      select: 'donationCode donor collectionStatus screeningStatus',
      populate: { path: 'donor', select: 'donorCode firstName middleName lastName' },
    });
  if (!batch) throw ApiError.notFound('Batch not found');
  const bottles = await Inventory.find({ batch: batch._id, unitType: 'Bottle' }).select('-movements').sort({ bottleNumber: 1 });
  return { ...batch.toJSON(), bottleInventory: bottles.map((b) => b.toJSON()) };
}

/** Creates a Draft batch. Bags move to Processing so they cannot be batched twice. */
async function create(req, { bottles, notes }) {
  try {
    return await withTransaction((session) => createInSession(req, { bottles, notes }, session));
  } catch (err) {
    if (err && err.code === 11000) throw ApiError.conflict('One of these bags is already in another batch');
    throw err;
  }
}

/** Same as create, inside a transaction the caller owns. */
async function createInSession(req, { bottles, notes }, session) {
      const ids = bottles.flatMap((b) => b.inventoryIds.map(String));
      const items = await Inventory.find({ _id: { $in: ids } }).populate(BAG_POPULATE).session(session);
      const bags = {};
      for (const item of items) {
        const reason = bagEligibility(item);
        bags[String(item._id)] = { volumeMl: item.currentVolumeMl, eligible: !reason, reason, item };
      }
      const errors = bottlePlanErrors(bottles, bags);
      if (errors.length) throw ApiError.badRequest(errors.join('; '));
      for (const item of items) assertInScope(req.user, 'facility', item.facility);

      const batchNumber = await Counter.next('BT', session);
      const donations = [...new Set(items.map((i) => String(i.donation._id)))];
      const [batch] = await MilkBatch.create(
        [
          {
            batchNumber,
            bottles: bottles.map((b, i) => ({
              bottleNumber: i + 1,
              volumeMl: b.volumeMl,
              bags: b.inventoryIds.map((id) => {
                const { item } = bags[String(id)];
                return { donation: item.donation._id, bagCode: item.bagCode, volumeMl: item.currentVolumeMl };
              }),
            })),
            donations,
            assignedStaff: [req.user._id],
            notes,
            createdBy: req.user._id,
            statusHistory: [{ to: 'Draft', by: req.user._id }],
          },
        ],
        { session }
      );

      for (const item of items) {
        item.movements.push({ type: 'StatusChange', by: req.user._id, previousStatus: item.status, newStatus: 'Processing', remarks: `Added to batch ${batchNumber}` });
        item.status = 'Processing';
        item.batch = batch._id;
        await item.save({ session });
      }
      await audit.log({ req, action: 'batch.created', entityType: 'MilkBatch', entityId: batch._id, details: { bottles: batch.bottleCount, totalVolumeMl: batch.totalVolumeMl }, session });
      return batch;
}

/**
 * Called when a donation's screening is Cleared: its stored bags move to
 * AwaitingPasteurization and go into Draft batches, one bag per bottle with the
 * bag's volume as the planned fill. Staff review the Draft before starting it.
 * Bags over the bottle limit, or with a pending transfer, stay for manual batching.
 * Returns { batches, skipped }.
 */
async function autoBatchDonation(req, donation, session) {
  const items = await Inventory.find({ donation: donation._id, unitType: 'Bag', status: 'PendingScreening', batch: null }).session(session);
  const ready = [];
  const skipped = [];
  // Pasteurization freezer per facility: the first active unit with purpose AwaitingPasteurization.
  const freezers = {};
  const freezerFor = async (facility) => {
    if (!(facility in freezers)) {
      freezers[facility] = await StorageUnit.findOne({ facility, purpose: 'AwaitingPasteurization', active: true }).sort({ code: 1 }).session(session);
    }
    return freezers[facility];
  };
  for (const item of items) {
    if (item.pendingTransfer) {
      skipped.push(`${item.bagCode} has a pending transfer`);
      continue;
    }
    const unit = await freezerFor(item.facility);
    if (unit && unit.code !== item.storageUnit) {
      const from = `${item.facility} / ${item.storageUnit}`;
      const to = `${unit.facility} / ${unit.code}`;
      item.movements.push({
        type: 'Transfer',
        by: req.user._id,
        quantityMl: item.currentVolumeMl,
        previousLocation: from,
        newLocation: to,
        previousStatus: item.status,
        newStatus: 'AwaitingPasteurization',
        receivingConfirmedBy: req.user._id,
        receivingConfirmedAt: new Date(),
        remarks: 'Moved automatically: donor screening cleared',
      });
      item.storageUnit = unit.code;
    } else {
      // No dedicated pasteurization freezer (the usual case since fridges are only
      // Unpasteurized or Pasteurized): the bag stays in the fridge it was received into.
      item.movements.push({ type: 'StatusChange', by: req.user._id, previousStatus: item.status, newStatus: 'AwaitingPasteurization', remarks: 'Donor screening cleared' });
    }
    item.status = 'AwaitingPasteurization';
    await item.save({ session });
    if (item.currentVolumeMl > MAX_BOTTLE_ML) skipped.push(`${item.bagCode} is over ${MAX_BOTTLE_ML} mL; batch it manually`);
    else ready.push(item);
  }

  const batches = [];
  for (let i = 0; i < ready.length; i += MAX_BOTTLES) {
    const chunk = ready.slice(i, i + MAX_BOTTLES);
    const bottles = chunk.map((item) => ({ volumeMl: item.currentVolumeMl, inventoryIds: [item._id] }));
    batches.push(await createInSession(req, { bottles, notes: `Created automatically when donation ${donation.donationCode} was cleared` }, session));
  }
  return { batches, skipped };
}

/** Returns the batch's raw bags to a status, e.g. on rejection or draft deletion. */
async function releaseBags(batch, status, remarks, by, session) {
  const items = await Inventory.find({ batch: batch._id, unitType: 'Bag', status: 'Processing' }).session(session);
  for (const item of items) {
    item.movements.push({ type: 'StatusChange', by, previousStatus: item.status, newStatus: status, remarks });
    item.status = status;
    await item.save({ session });
  }
}

/** Deletes a Draft batch and returns its bags to AwaitingPasteurization. */
async function removeDraft(req, id) {
  return withTransaction(async (session) => {
    const batch = await MilkBatch.findById(id).session(session);
    if (!batch) throw ApiError.notFound('Batch not found');
    if (batch.status !== 'Draft') throw ApiError.conflict('Only Draft batches can be deleted');
    await releaseBags(batch, 'AwaitingPasteurization', `Batch ${batch.batchNumber} draft deleted`, req.user._id, session);
    await Inventory.updateMany({ batch: batch._id, unitType: 'Bag' }, { $set: { batch: null } }, { session });
    await MilkBatch.deleteOne({ _id: batch._id }, { session });
    await audit.log({ req, action: 'batch.draft_deleted', entityType: 'MilkBatch', entityId: batch._id, details: { batchNumber: batch.batchNumber }, session });
    return { deleted: true };
  });
}

/**
 * Advances a batch one step. On rejection, raw bags go to Quarantine (before
 * bottling) or bottles go to Quarantine (after), for staff to decide on disposal.
 */
async function advance(req, id, step, outcome, input = {}) {
  let unit = null;
  if (step === 'cooling' && outcome === 'Completed') {
    unit = await StorageUnit.findById(input.storageUnitId);
    if (!unit || !unit.active) throw ApiError.badRequest('Choose an active storage unit for the cooled bottles');
    assertInScope(req.user, 'facility', unit.facility);
  }

  return withTransaction(async (session) => {
    const batch = await MilkBatch.findById(id).session(session);
    if (!batch) throw ApiError.notFound('Batch not found');
    const { next, error } = nextStatus(batch.status, step, outcome);
    if (error) throw ApiError.conflict(error);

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
        // The status machine already blocks skipped stages; this re-checks the stored records.
        if (outcome === 'Approved') {
          const missing = [
            p.prePasteurization.result !== 'Passed' && 'pre-pasteurization test',
            p.pasteurization.status !== 'Completed' && 'pasteurization',
            p.postPasteurization.result !== 'Passed' && 'post-pasteurization test',
            p.cooling.status !== 'Completed' && 'cooling',
          ].filter(Boolean);
          if (missing.length) throw ApiError.conflict(`Cannot approve: ${missing.join(', ')} not completed and passed`);
        }
        p.finalApproval = { status: outcome, approvedBy: req.user._id, approvedAt: now, notes: input.notes };
        batch.approvalStatus = outcome;
        break;
      default:
        break;
    }
    if (outcome === 'Failed') batch.processingStatus = 'Failed';
    batch.statusHistory.push({ from: batch.status, to: next, by: req.user._id, note: input.notes });
    batch.status = next;
    await batch.save({ session });

    if (step === 'cooling' && outcome === 'Completed') await bottle(req, batch, unit, session);
    if (next === 'Approved') await releaseBottles(req, batch, input.expirationDate, session);
    if (next === 'Rejected') {
      const remarks = `Batch ${batch.batchNumber} rejected at ${step}`;
      await releaseBags(batch, 'Quarantine', remarks, req.user._id, session);
      const bottles = await Inventory.find({ batch: batch._id, unitType: 'Bottle', status: 'PendingApproval' }).session(session);
      for (const b of bottles) {
        b.movements.push({ type: 'StatusChange', by: req.user._id, previousStatus: b.status, newStatus: 'Quarantine', remarks });
        b.status = 'Quarantine';
        await b.save({ session });
      }
    }
    await audit.log({ req, action: `batch.${step}`, entityType: 'MilkBatch', entityId: batch._id, details: { outcome, status: next }, session });
    return batch;
  });
}

/** After cooling: one Inventory record per bottle, PendingApproval. Raw bags are used up. */
async function bottle(req, batch, unit, session) {
  const now = new Date();
  await Inventory.create(
    batch.bottles.map((b) => ({
      inventoryCode: `${batch.batchNumber}-B${String(b.bottleNumber).padStart(2, '0')}`,
      unitType: 'Bottle',
      batch: batch._id,
      bottleNumber: b.bottleNumber,
      initialVolumeMl: b.volumeMl,
      currentVolumeMl: b.volumeMl,
      facility: unit.facility,
      storageUnit: unit.code,
      storageDate: now,
      status: 'PendingApproval',
      movements: [
        {
          type: 'Received',
          at: now,
          by: req.user._id,
          quantityMl: b.volumeMl,
          newLocation: `${unit.facility} / ${unit.code}`,
          newStatus: 'PendingApproval',
          receivingConfirmedBy: req.user._id,
          receivingConfirmedAt: now,
          remarks: `Bottled from batch ${batch.batchNumber}`,
        },
      ],
    })),
    { session, ordered: true }
  );
  const bags = await Inventory.find({ batch: batch._id, unitType: 'Bag', status: 'Processing' }).session(session);
  for (const bag of bags) {
    bag.movements.push({ type: 'QuantityAdjustment', by: req.user._id, quantityMl: -bag.currentVolumeMl, previousStatus: 'Processing', newStatus: 'Processing', remarks: `Pooled into batch ${batch.batchNumber}` });
    bag.currentVolumeMl = 0;
    await bag.save({ session });
  }
}

async function releaseBottles(req, batch, expirationDate, session) {
  const bottles = await Inventory.find({ batch: batch._id, unitType: 'Bottle', status: 'PendingApproval' }).session(session);
  for (const b of bottles) {
    b.movements.push({ type: 'StatusChange', by: req.user._id, previousStatus: b.status, newStatus: 'Released', remarks: `Batch ${batch.batchNumber} approved` });
    b.status = 'Released';
    b.expirationDate = expirationDate;
    await b.save({ session });
  }
}

module.exports = { bagEligibility, eligibleBags, list, get, create, autoBatchDonation, removeDraft, advance };
