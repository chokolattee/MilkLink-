// Milk storage inventory: listing (raw bags and pasteurized bottles), one record,
// stored collections and totals. Inventory records are created only by receiving
// (donationService.receive) and pasteurization (batchService); storage transfers,
// manual quarantine, manual disposal and manual expiry are not part of the workflow.
const { Inventory } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { applyScope, assertInScope } = require('../utils/scope');

async function list(req, query, pagination) {
  const filter = {};
  for (const k of ['status', 'facility', 'storageUnit', 'donation', 'unitType', 'batch']) if (query[k]) filter[k] = query[k];
  if (query.expiringBefore) filter.expirationDate = { $ne: null, $lte: query.expiringBefore };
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
    populate: [
      { path: 'donation', select: 'donationCode screeningStatus' },
      // Pasteurized bottles trace back to their batch (and through it to source donations).
      { path: 'batch', select: 'batchNumber status approvalStatus' },
    ],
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

/**
 * Stored milk per received donation: the raw-bag Inventory records grouped by the
 * donation they came from. A read-only view over Inventory; nothing is stored twice.
 */
async function storedCollections(req, query) {
  const match = applyScope({ unitType: 'Bag', donation: { $ne: null } }, req.user, 'facility', 'facility');
  if (query.storageUnit) match.storageUnit = query.storageUnit;
  const rows = await Inventory.aggregate([
    { $match: match },
    { $sort: { storageDate: 1, bagCode: 1 } },
    {
      $group: {
        _id: '$donation',
        bagCount: { $sum: 1 },
        initialVolumeMl: { $sum: '$initialVolumeMl' },
        currentVolumeMl: { $sum: '$currentVolumeMl' },
        storageUnits: { $addToSet: '$storageUnit' },
        facility: { $first: '$facility' },
        statuses: { $addToSet: '$status' },
        storageDate: { $min: '$storageDate' },
        expirationDate: { $min: '$expirationDate' },
        firstMovement: { $first: { $arrayElemAt: ['$movements', 0] } },
      },
    },
    { $sort: { storageDate: -1 } },
    { $limit: 500 },
    { $lookup: { from: 'donations', localField: '_id', foreignField: '_id', as: 'donation', pipeline: [{ $project: { donationCode: 1, donor: 1, collectionDate: 1, collectionOutpost: 1, screeningStatus: 1, collectionStatus: 1, 'bags.collectionDate': 1 } }] } },
    { $unwind: '$donation' },
    { $lookup: { from: 'donors', localField: 'donation.donor', foreignField: '_id', as: 'donor', pipeline: [{ $project: { donorCode: 1, firstName: 1, lastName: 1, donorType: 1 } }] } },
    { $lookup: { from: 'users', localField: 'firstMovement.by', foreignField: '_id', as: 'receivedBy', pipeline: [{ $project: { fullName: 1 } }] } },
    { $lookup: { from: 'storageunits', localField: 'storageUnits', foreignField: 'code', as: 'units', pipeline: [{ $project: { code: 1, name: 1 } }] } },
  ]);
  const rx = searchRegex(query.q);
  return rows
    .map((r) => {
      const dates = (r.donation.bags || []).map((b) => b.collectionDate).filter(Boolean).sort((a, b) => a - b);
      const donor = r.donor[0] || null;
      return {
        _id: String(r._id),
        donation: { _id: String(r.donation._id), donationCode: r.donation.donationCode, collectionDate: r.donation.collectionDate, collectionOutpost: r.donation.collectionOutpost, screeningStatus: r.donation.screeningStatus, collectionStatus: r.donation.collectionStatus },
        donor,
        bagCount: r.bagCount,
        initialVolumeMl: r.initialVolumeMl,
        currentVolumeMl: r.currentVolumeMl,
        facility: r.facility,
        storageUnits: r.units.length ? r.units : r.storageUnits.filter(Boolean).map((code) => ({ code, name: null })),
        statuses: r.statuses,
        storageDate: r.storageDate,
        expirationDate: r.expirationDate,
        expressedFrom: dates[0] || null,
        expressedTo: dates[dates.length - 1] || null,
        receivedBy: r.receivedBy[0] || null,
        receivedAt: r.firstMovement ? r.firstMovement.at : r.storageDate,
      };
    })
    .filter((r) => !rx || rx.test(r.donation.donationCode) || (r.donor && (rx.test(r.donor.donorCode) || rx.test(`${r.donor.firstName} ${r.donor.lastName}`))));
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

module.exports = { list, get, storedCollections, summary };
