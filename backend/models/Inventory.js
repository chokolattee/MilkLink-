const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

// Inventory uses the four storage and processing stages (statuses.json
// milkStages) as its only classification:
//   A RawAwaitingDonorScreening   raw milk, donor not yet Qualified
//   B RawForPasteurization        raw milk, donor Qualified, before pasteurization
//   C PasteurizedAwaitingCulture  pasteurized bottles awaiting culture results and approval
//   D PasteurizedForDispensing    approved bottles, the only milk that can be dispensed
// `state` says whether the milk is still counted in stock (statuses.json inventoryStates):
//   InStock / Reserved  counted in its stage
//   Dispensed           given out on a milk request
//   Pooled              raw milk poured into its batch's bottles (volume moves to them)
//   Discarded           not usable (failed screening, rejected batch, staff discard)
// Only services move milk, and every move writes one movement entry.

const movementSchema = new Schema(
  {
    activity: {
      type: String,
      enum: ['Stored', 'StageChanged', 'AddedToBatch', 'RemovedFromBatch', 'Pooled', 'Reserved', 'ReservationReleased', 'Dispensed', 'Discarded'],
      required: true,
    },
    at: { type: Date, default: Date.now },
    by: { type: ObjectId, ref: 'User', required: true },
    fromStage: { type: String, enum: [...statuses.milkStages, null], default: null },
    toStage: { type: String, enum: [...statuses.milkStages, null], default: null },
    quantityMl: Number,
    location: String,
    remarks: { type: String, maxlength: 1000 },
    batch: { type: ObjectId, ref: 'MilkBatch', default: null },
    relatedRequest: { type: ObjectId, ref: 'Request', default: null },
  },
  { _id: false }
);

// One record per donation (raw milk) or per pasteurized bottle. Moves update
// the record in place; they never create a second record for the same milk.
const inventorySchema = new Schema(
  {
    inventoryCode: { type: String, required: true, unique: true, immutable: true },
    unitType: { type: String, enum: ['RawMilk', 'Bottle'], required: true, immutable: true },
    donation: { type: ObjectId, ref: 'Donation', default: null, immutable: true },
    batch: { type: ObjectId, ref: 'MilkBatch', default: null },
    bottleNumber: { type: Number, default: null },
    initialVolumeMl: { type: Number, required: true, min: 0, immutable: true },
    currentVolumeMl: { type: Number, required: true, min: 0 },
    facility: { type: String, trim: true, maxlength: 100 },
    storageUnit: { type: String, trim: true, maxlength: 60 },
    storageDate: { type: Date, default: Date.now },
    expirationDate: { type: Date, default: null },
    stage: { type: String, enum: statuses.milkStages, required: true },
    state: { type: String, enum: statuses.inventoryStates, default: 'InStock' },
    // Set while an approved bottle is Reserved for (or Dispensed to) a milk request.
    reservedFor: { type: ObjectId, ref: 'Request', default: null },
    movements: { type: [movementSchema], default: [] },
  },
  { timestamps: true }
);

// A donation has exactly one raw-milk unit; a batch numbers its bottles once.
inventorySchema.index({ donation: 1 }, { unique: true, partialFilterExpression: { unitType: 'RawMilk' } });
inventorySchema.index({ batch: 1, bottleNumber: 1 }, { unique: true, partialFilterExpression: { unitType: 'Bottle' } });
inventorySchema.index({ stage: 1, state: 1, facility: 1, storageUnit: 1 });
inventorySchema.index({ expirationDate: 1 });
inventorySchema.index({ reservedFor: 1 }, { partialFilterExpression: { reservedFor: { $type: 'objectId' } } });

baseToJSON(inventorySchema);

module.exports = mongoose.model('Inventory', inventorySchema);
