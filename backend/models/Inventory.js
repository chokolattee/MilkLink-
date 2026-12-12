const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const movementSchema = new Schema({
  type: { type: String, enum: ['Received', 'Transfer', 'StatusChange', 'QuantityAdjustment', 'Allocation', 'Dispense', 'Disposal'], required: true },
  at: { type: Date, default: Date.now },
  by: { type: ObjectId, ref: 'User', required: true },
  quantityMl: { type: Number },
  previousLocation: String,
  newLocation: String,
  previousStatus: String,
  newStatus: String,
  receivingConfirmedBy: { type: ObjectId, ref: 'User', default: null },
  receivingConfirmedAt: { type: Date, default: null },
  remarks: { type: String, maxlength: 1000 },
  relatedRequest: { type: ObjectId, ref: 'Request', default: null },
});

// One record per raw bag (before pasteurization) or per pasteurized bottle.
// Transfers update this record in place; they never create duplicates.
const inventorySchema = new Schema(
  {
    inventoryCode: { type: String, required: true, unique: true, immutable: true },
    unitType: { type: String, enum: ['Bag', 'Bottle'], required: true, immutable: true },
    bagCode: { type: String, default: null, immutable: true },
    donation: { type: ObjectId, ref: 'Donation', default: null },
    batch: { type: ObjectId, ref: 'MilkBatch', default: null },
    bottleNumber: { type: Number, default: null },
    initialVolumeMl: { type: Number, required: true, min: 0, immutable: true },
    currentVolumeMl: { type: Number, required: true, min: 0 },
    allocatedVolumeMl: { type: Number, default: 0, min: 0 },
    facility: { type: String, trim: true, maxlength: 100 },
    storageUnit: { type: String, trim: true, maxlength: 60 },
    storageDate: { type: Date, default: Date.now },
    expirationDate: { type: Date, default: null },
    status: { type: String, enum: statuses.inventoryStatuses, required: true },
    // Set while a released bottle is Reserved for (or Dispensed to) a milk request.
    // Reservation is whole-bottle: a reserved bottle is never offered to another request.
    reservedFor: { type: ObjectId, ref: 'Request', default: null },
    movements: { type: [movementSchema], default: [] },
    // A started transfer waits here until the receiving side confirms it.
    pendingTransfer: {
      type: new Schema(
        {
          toFacility: String,
          toStorageUnit: { type: String, default: null },
          toStatus: { type: String, enum: statuses.inventoryStatuses },
          remarks: { type: String, maxlength: 1000 },
          initiatedBy: { type: ObjectId, ref: 'User' },
          initiatedAt: Date,
        },
        { _id: false }
      ),
      default: null,
    },
  },
  { timestamps: true }
);

inventorySchema.pre('validate', function checkQuantities() {
  if (this.allocatedVolumeMl > this.currentVolumeMl) {
    this.invalidate('allocatedVolumeMl', 'Allocated volume cannot exceed current volume');
  }
});

inventorySchema.index({ bagCode: 1 }, { unique: true, partialFilterExpression: { unitType: 'Bag' } });
inventorySchema.index({ batch: 1, bottleNumber: 1 }, { unique: true, partialFilterExpression: { unitType: 'Bottle' } });
inventorySchema.index({ status: 1, facility: 1, storageUnit: 1 });
inventorySchema.index({ expirationDate: 1 });
inventorySchema.index({ reservedFor: 1 }, { partialFilterExpression: { reservedFor: { $type: 'objectId' } } });

baseToJSON(inventorySchema);

module.exports = mongoose.model('Inventory', inventorySchema);
