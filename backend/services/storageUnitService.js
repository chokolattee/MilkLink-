// Freezers and refrigerators. Admins manage them; staff pick from them.
// Occupied and remaining capacity are always computed from Inventory, never stored.
const { StorageUnit, Inventory, Counter } = require('../models');

// Facility recorded on fridges created by unscoped users (admins).
const DEFAULT_FACILITY = 'Milk Bank';
const ApiError = require('../utils/ApiError');
const { applyScope } = require('../utils/scope');
const audit = require('./auditService');

// Milk still physically in a unit: everything except dispensed, expired or disposed
// units (same definition as the dashboard's stock figures). Reserved bottles stay
// in the fridge until they are dispensed.
const HELD_STATUSES = ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'PendingApproval', 'Released', 'Reserved'];

/** Volume held per unit code, from the Inventory records placed in it. */
async function occupiedByCode(codes, session = null) {
  if (!codes.length) return {};
  const agg = Inventory.aggregate([
    { $match: { storageUnit: { $in: codes }, status: { $in: HELD_STATUSES } } },
    { $group: { _id: '$storageUnit', volumeMl: { $sum: '$currentVolumeMl' } } },
  ]);
  if (session) agg.session(session);
  const rows = await agg;
  return Object.fromEntries(rows.map((r) => [r._id, r.volumeMl]));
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
  if (query.purpose) filter.purpose = query.purpose;
  if (query.active !== 'all') filter.active = true;
  applyScope(filter, req.user, 'facility', 'facility');
  let units = await StorageUnit.find(filter).sort({ facility: 1, code: 1 }).limit(500);
  // Filtered after loading: units saved before storageType existed get it from the schema default.
  if (query.storageType) units = units.filter((u) => u.storageType === query.storageType);
  return withCapacity(units);
}

async function create(req, input) {
  // The form asks only for name, capacity and status: the rest is filled in here.
  // New fridges are Unpasteurized so they can receive collected milk; fridges saved
  // earlier keep whatever storage type they have.
  const data = {
    name: input.name,
    capacityMl: input.capacityMl,
    active: input.active,
    code: await Counter.next('FR'),
    facility: (req.user.facilities && req.user.facilities[0]) || DEFAULT_FACILITY,
    storageType: 'Unpasteurized',
    purpose: 'General',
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

module.exports = { list, create, update, occupiedByCode, withCapacity, HELD_STATUSES };
