// Freezers and refrigerators. Admins manage them; staff pick from them.
// Occupied and remaining capacity are always computed from the donation and
// batch records, never stored.
const { StorageUnit, Donation, MilkBatch, Counter } = require('../models');

// Facility recorded on fridges created by unscoped users (admins).
const DEFAULT_FACILITY = 'Milk Bank';
const ApiError = require('../utils/ApiError');
const { applyScope } = require('../utils/scope');
const audit = require('./auditService');

const RAW_STAGES = ['RawAwaitingDonorScreening', 'RawForPasteurization'];
const PASTEURIZED_STAGES = ['PasteurizedAwaitingCulture', 'PasteurizedForDispensing'];

/**
 * Volume held per unit code. Raw milk is counted on its donation (stages A-B);
 * from pasteurization on it is counted once, on its batch (stages C-D,
 * undispensed volume). The same milk is never counted in both.
 */
async function occupiedByCode(codes, session = null) {
  if (!codes.length) return {};
  const raw = Donation.aggregate([
    { $match: { storageUnit: { $in: codes }, inventoryState: 'InStock', milkStage: { $in: RAW_STAGES } } },
    { $group: { _id: '$storageUnit', volumeMl: { $sum: '$totalVolumeMl' } } },
  ]);
  const pasteurized = MilkBatch.aggregate([
    { $match: { storageUnit: { $in: codes }, stage: { $in: PASTEURIZED_STAGES } } },
    { $group: { _id: '$storageUnit', volumeMl: { $sum: { $subtract: ['$totalVolumeMl', { $add: ['$dispensedVolumeMl', '$discardedVolumeMl'] }] } } } },
  ]);
  if (session) {
    raw.session(session);
    pasteurized.session(session);
  }
  const out = {};
  for (const r of [...(await raw), ...(await pasteurized)]) out[r._id] = (out[r._id] || 0) + Math.max(0, r.volumeMl);
  return out;
}

function capacityOf(unit, occupiedMl) {
  const capacityMl = unit.capacityMl == null ? null : unit.capacityMl;
  return {
    occupiedMl,
    remainingMl: capacityMl == null ? null : Math.max(capacityMl - occupiedMl, 0),
  };
}

/** Unit JSON with occupiedMl and remainingMl added. */
async function withCapacity(units, session = null) {
  const occupied = await occupiedByCode(units.map((u) => u.code), session);
  return units.map((u) => ({ ...u.toJSON(), ...capacityOf(u, occupied[u.code] || 0) }));
}

async function list(req, query) {
  const filter = {};
  if (query.facility) filter.facility = query.facility;
  if (query.storageType) filter.storageType = query.storageType;
  if (query.active !== 'all') filter.active = true;
  applyScope(filter, req.user, 'facility', 'facility');
  const units = await StorageUnit.find(filter).sort({ facility: 1, code: 1 }).limit(500);
  return withCapacity(units);
}

async function create(req, input) {
  // The form asks for name, storage type, capacity and status: the rest is filled in here.
  // Unpasteurized fridges hold raw donations (stages A-B); Pasteurized ones hold batches (C-D).
  const data = {
    name: input.name,
    capacityMl: input.capacityMl,
    active: input.active,
    code: await Counter.next('FR'),
    facility: (req.user.facilities && req.user.facilities[0]) || DEFAULT_FACILITY,
    storageType: input.storageType,
  };
  if (await StorageUnit.exists({ code: data.code })) throw ApiError.conflict('A storage unit with this code already exists');
  const unit = await StorageUnit.create({ ...data, createdBy: req.user._id });
  await audit.log({ req, action: 'storage_unit.created', entityType: 'StorageUnit', entityId: unit._id, details: { code: unit.code } });
  return (await withCapacity([unit]))[0];
}

async function update(req, id, input) {
  const unit = await StorageUnit.findById(id);
  if (!unit) throw ApiError.notFound('Storage unit not found');
  if (input.capacityMl != null) {
    const occupied = (await occupiedByCode([unit.code]))[unit.code] || 0;
    if (input.capacityMl < occupied) {
      throw ApiError.conflict(`The unit already holds ${occupied} mL. Maximum capacity cannot be set below that.`);
    }
  }
  Object.assign(unit, input);
  await unit.save();
  await audit.log({ req, action: 'storage_unit.updated', entityType: 'StorageUnit', entityId: unit._id, details: { fields: Object.keys(input) } });
  return (await withCapacity([unit]))[0];
}

module.exports = { list, create, update, occupiedByCode, withCapacity, RAW_STAGES, PASTEURIZED_STAGES };
