// Raw milk storage: inventory listing and two-step (start, confirm) storage transfers.
const { Inventory, StorageUnit } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { withTransaction } = require('../utils/transaction');
const { applyScope, assertInScope } = require('../utils/scope');
const audit = require('./auditService');

const { transitionError } = require('../utils/transferRules');

async function list(req, query, pagination) {
  const filter = {};
  for (const k of ['status', 'facility', 'storageUnit', 'donation', 'unitType', 'batch']) if (query[k]) filter[k] = query[k];
  if (query.expiringBefore) filter.expirationDate = { $ne: null, $lte: query.expiringBefore };
  if (query.pendingTransfer === 'true') filter.pendingTransfer = { $ne: null };
  if (query.pendingTransfer === 'false') filter.pendingTransfer = null;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ inventoryCode: rx }, { bagCode: rx }];
  applyScope(filter, req.user, 'facility', 'facility');
  return paginate(Inventory, filter, pagination, {
    sort: sortFrom(
      query.sort,
      {
        inventoryCode: 'inventoryCode', storageDate: 'storageDate', expirationDate: 'expirationDate', currentVolumeMl: 'currentVolumeMl',
        status: 'status', facility: 'facility', storageUnit: 'storageUnit',
      },
      { storageDate: -1 }
    ),
    select: '-movements',
    populate: { path: 'donation', select: 'donationCode screeningStatus' },
  });
}

async function get(req, id) {
  const item = await Inventory.findById(id)
    .populate('donation', 'donationCode screeningStatus collectionDate')
    .populate('movements.by movements.receivingConfirmedBy pendingTransfer.initiatedBy', 'fullName');
  if (!item) throw ApiError.notFound('Inventory record not found');
  assertInScope(req.user, 'facility', item.facility);
  return item;
}

async function loadItems(ids, session) {
  const items = await Inventory.find({ _id: { $in: ids } }).populate('donation', 'screeningStatus').session(session);
  if (items.length !== new Set(ids.map(String)).size) throw ApiError.notFound('One or more inventory records were not found');
  return items;
}

async function startTransfer(req, { inventoryIds, toStorageUnitId, toStatus, remarks }) {
  let unit = null;
  if (toStorageUnitId) {
    unit = await StorageUnit.findById(toStorageUnitId);
    if (!unit || !unit.active) throw ApiError.badRequest('Choose an active storage unit');
  }
  return withTransaction(async (session) => {
    const items = await loadItems(inventoryIds, session);
    for (const item of items) {
      assertInScope(req.user, 'facility', item.facility);
      if (item.pendingTransfer) throw ApiError.conflict(`${item.inventoryCode} already has a pending transfer`);
      const err = transitionError(item.status, toStatus, {
        screeningStatus: item.donation && item.donation.screeningStatus,
        hasUnit: Boolean(unit),
        remarks,
      });
      if (err) throw ApiError.conflict(`${item.inventoryCode}: ${err}`);
      item.pendingTransfer = {
        toFacility: unit ? unit.facility : item.facility,
        toStorageUnit: unit ? unit.code : null,
        toStatus,
        remarks,
        initiatedBy: req.user._id,
        initiatedAt: new Date(),
      };
      await item.save({ session });
    }
    await audit.log({ req, action: 'inventory.transfer_started', entityType: 'Inventory', entityId: items[0]._id, details: { count: items.length, toStatus, toStorageUnit: unit && unit.code }, session });
    return items.map((i) => i.toJSON());
  });
}

/**
 * The receiving side confirms. Clearance is checked again in case screening
 * changed after the transfer started.
 */
async function confirmTransfer(req, { inventoryIds, remarks }) {
  return withTransaction(async (session) => {
    const items = await loadItems(inventoryIds, session);
    const now = new Date();
    for (const item of items) {
      const p = item.pendingTransfer;
      if (!p) throw ApiError.conflict(`${item.inventoryCode} has no pending transfer`);
      assertInScope(req.user, 'facility', p.toFacility);
      if (p.toStatus === 'AwaitingPasteurization' && (!item.donation || item.donation.screeningStatus !== 'Cleared')) {
        throw ApiError.conflict(`${item.inventoryCode}: donor screening is no longer Cleared`);
      }
      const disposal = p.toStatus === 'Disposed';
      item.movements.push({
        type: disposal ? 'Disposal' : 'Transfer',
        at: now,
        by: p.initiatedBy,
        quantityMl: item.currentVolumeMl,
        previousLocation: `${item.facility} / ${item.storageUnit}`,
        newLocation: disposal ? null : `${p.toFacility} / ${p.toStorageUnit}`,
        previousStatus: item.status,
        newStatus: p.toStatus,
        receivingConfirmedBy: req.user._id,
        receivingConfirmedAt: now,
        remarks: [p.remarks, remarks].filter(Boolean).join(' | ').slice(0, 1000),
      });
      item.status = p.toStatus;
      if (!disposal) {
        item.facility = p.toFacility;
        item.storageUnit = p.toStorageUnit;
      }
      item.pendingTransfer = null;
      await item.save({ session });
    }
    await audit.log({ req, action: 'inventory.transfer_confirmed', entityType: 'Inventory', entityId: items[0]._id, details: { count: items.length }, session });
    return items.map((i) => i.toJSON());
  });
}

async function cancelTransfer(req, { inventoryIds, remarks }) {
  return withTransaction(async (session) => {
    const items = await loadItems(inventoryIds, session);
    for (const item of items) {
      if (!item.pendingTransfer) throw ApiError.conflict(`${item.inventoryCode} has no pending transfer`);
      assertInScope(req.user, 'facility', item.facility);
      item.pendingTransfer = null;
      await item.save({ session });
    }
    await audit.log({ req, action: 'inventory.transfer_cancelled', entityType: 'Inventory', entityId: items[0]._id, details: { count: items.length, remarks }, session });
    return items.map((i) => i.toJSON());
  });
}

/**
 * Marks released bottles past the expiration date entered at approval as Expired.
 * Safe to run repeatedly; a scheduler can call it in Phase 9.
 */
async function expireDue(req) {
  const filter = applyScope({ status: 'Released', expirationDate: { $ne: null, $lte: new Date() } }, req.user, 'facility', 'facility');
  const items = await Inventory.find(filter).limit(1000);
  for (const item of items) {
    item.movements.push({ type: 'StatusChange', by: req.user._id, previousStatus: 'Released', newStatus: 'Expired', remarks: 'Past expiration date' });
    item.status = 'Expired';
    await item.save();
  }
  if (items.length) await audit.log({ req, action: 'inventory.expired', entityType: 'Inventory', entityId: items[0]._id, details: { count: items.length } });
  return { expired: items.length };
}

/** Totals per status for the dashboard. */
async function summary(req) {
  const match = applyScope({}, req.user, 'facility', 'facility');
  return Inventory.aggregate([
    { $match: match },
    { $group: { _id: '$status', count: { $sum: 1 }, volumeMl: { $sum: '$currentVolumeMl' } } },
    { $sort: { _id: 1 } },
  ]);
}

module.exports = { list, get, startTransfer, confirmTransfer, cancelTransfer, expireDue, summary };
