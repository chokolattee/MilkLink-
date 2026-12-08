// Freezers and refrigerators. Admins manage them; staff pick from them.
const { StorageUnit } = require('../models');
const ApiError = require('../utils/ApiError');
const { applyScope } = require('../utils/scope');
const audit = require('./auditService');

async function list(req, query) {
  const filter = {};
  if (query.facility) filter.facility = query.facility;
  if (query.purpose) filter.purpose = query.purpose;
  if (query.active !== 'all') filter.active = true;
  applyScope(filter, req.user, 'facility', 'facility');
  return StorageUnit.find(filter).sort({ facility: 1, code: 1 }).limit(500);
}

async function create(req, input) {
  if (await StorageUnit.exists({ code: input.code })) throw ApiError.conflict('A storage unit with this code already exists');
  const unit = await StorageUnit.create({ ...input, createdBy: req.user._id });
  await audit.log({ req, action: 'storage_unit.created', entityType: 'StorageUnit', entityId: unit._id, details: { code: unit.code } });
  return unit;
}

async function update(req, id, input) {
  const unit = await StorageUnit.findById(id);
  if (!unit) throw ApiError.notFound('Storage unit not found');
  Object.assign(unit, input);
  await unit.save();
  await audit.log({ req, action: 'storage_unit.updated', entityType: 'StorageUnit', entityId: unit._id, details: { fields: Object.keys(input) } });
  return unit;
}

module.exports = { list, create, update };
