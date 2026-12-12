const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

// A recipient's milk request, processed the TCHMB way:
//   Pending   submitted; waiting for review or for enough released milk
//   Reserved  whole released bottles are reserved for it (reservation = approval)
//   Done      milk dispensed and the hand-over signed by the recipient or representative
//   Canceled  canceled by an admin, with a reason
// Clinical decisions stay with milk bank personnel; MilkLink records them.
const requestSchema = new Schema(
  {
    requestNumber: { type: String, required: true, unique: true, immutable: true },
    recipient: { type: ObjectId, ref: 'Recipient', required: true, index: true },
    recipientName: { type: String, required: true },
    childName: { type: String, required: true },
    requestType: { type: String, enum: statuses.requestTypes, required: true },
    facility: { type: String, trim: true, maxlength: 150 },
    ward: { type: String, trim: true, maxlength: 100 },
    // Total requested volume = daily volume x number of days. Requests saved before
    // the daily/duration fields existed keep only the total.
    dailyVolumeMl: { type: Number, min: 1, default: null },
    durationDays: { type: Number, min: 1, default: null },
    requestedQuantityMl: { type: Number, required: true, min: 1 },
    requestDate: { type: Date, default: Date.now },
    // Who filed the request (the family's account, or the staff member filing for them).
    requestedBy: { type: ObjectId, ref: 'User', default: null },
    status: { type: String, enum: statuses.requestStatuses, default: 'Pending' },
    statusHistory: { type: [statusHistorySchema], default: [] },
    // Reserved bottles: one entry per whole bottle.
    allocations: [
      {
        _id: false,
        inventory: { type: ObjectId, ref: 'Inventory', required: true },
        batch: { type: ObjectId, ref: 'MilkBatch' },
        batchNumber: String,
        bottleNumber: Number,
        storageUnit: String,
        expirationDate: Date,
        quantityMl: { type: Number, required: true, min: 0 },
        allocatedBy: { type: ObjectId, ref: 'User' },
        allocatedAt: { type: Date, default: Date.now },
      },
    ],
    patientSnapshot: {
      childName: String,
      dateOfBirth: Date,
      ageDays: Number,
      weightKg: Number,
      gestationWeeks: Number,
      diagnosis: { type: String, maxlength: 1000 },
    },
    documents: {
      prescription: [{ type: ObjectId, ref: 'File' }],
      clinicalAbstract: [{ type: ObjectId, ref: 'File' }],
      others: [{ type: ObjectId, ref: 'File' }],
    },
    assessmentSnapshot: {
      assessedQuantityMl: Number,
      periodStart: Date,
      periodEnd: Date,
      notes: String,
    },
    reservation: {
      reservedBy: { type: ObjectId, ref: 'User' },
      reservedAt: Date,
      reservedQuantityMl: Number,
    },
    dispensing: {
      dispensedQuantityMl: { type: Number, min: 0 },
      // Dispensing date and time.
      releaseDate: Date,
      dispensedBy: { type: ObjectId, ref: 'User' },
      method: { type: String, enum: ['Pickup', 'Delivery', null], default: null },
      remarks: { type: String, maxlength: 1000 },
    },
    // Physical hand-over, signed by the recipient or an authorized representative.
    // The request becomes Done only after this signature is stored.
    handover: {
      receivedByName: { type: String, maxlength: 150 },
      relationship: { type: String, maxlength: 100 },
      quantityReceivedMl: { type: Number, min: 0 },
      handedOverAt: Date,
      signature: { type: ObjectId, ref: 'File' },
      confirmationPdf: { type: ObjectId, ref: 'File' },
      recordedBy: { type: ObjectId, ref: 'User' },
    },
    cancellation: {
      reason: { type: String, maxlength: 1000 },
      canceledBy: { type: ObjectId, ref: 'User' },
      canceledAt: Date,
    },
    idempotencyKey: { type: String, default: null },
  },
  { timestamps: true }
);

requestSchema.pre('validate', function checkQuantities() {
  const reserved = this.allocations.reduce((s, a) => s + a.quantityMl, 0);
  const d = this.dispensing && this.dispensing.dispensedQuantityMl;
  if (d != null && reserved > 0 && d > reserved) {
    this.invalidate('dispensing.dispensedQuantityMl', 'Released quantity cannot exceed the reserved quantity');
  }
  const h = this.handover && this.handover.quantityReceivedMl;
  if (h != null && d != null && h > d) {
    this.invalidate('handover.quantityReceivedMl', 'Received quantity cannot exceed the released quantity');
  }
});

requestSchema.index({ status: 1, requestDate: -1 });
requestSchema.index({ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } });

baseToJSON(requestSchema);

module.exports = mongoose.model('Request', requestSchema);
