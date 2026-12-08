const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const requestSchema = new Schema(
  {
    requestNumber: { type: String, required: true, unique: true, immutable: true },
    recipient: { type: ObjectId, ref: 'Recipient', required: true, index: true },
    recipientName: { type: String, required: true },
    childName: { type: String, required: true },
    requestType: { type: String, enum: statuses.requestTypes, required: true },
    facility: { type: String, trim: true, maxlength: 150 },
    ward: { type: String, trim: true, maxlength: 100 },
    requestedQuantityMl: { type: Number, required: true, min: 1 },
    approvedQuantityMl: { type: Number, default: null, min: 0 },
    requestDate: { type: Date, default: Date.now },
    status: { type: String, enum: statuses.requestStatuses, default: 'Submitted' },
    statusHistory: { type: [statusHistorySchema], default: [] },
    willingToWait: { type: Boolean, default: false },
    allocations: [
      {
        _id: false,
        inventory: { type: ObjectId, ref: 'Inventory', required: true },
        batch: { type: ObjectId, ref: 'MilkBatch' },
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
    approval: {
      reviewedBy: { type: ObjectId, ref: 'User' },
      reviewedAt: Date,
      decisionReason: { type: String, maxlength: 2000 },
      approvedQuantityMl: Number,
    },
    dispensing: {
      dispensedQuantityMl: { type: Number, min: 0 },
      releaseDate: Date,
      receivingPerson: { type: String, maxlength: 150 },
      dispensedBy: { type: ObjectId, ref: 'User' },
      method: { type: String, enum: ['Pickup', 'Delivery', null], default: null },
      deliveryDetails: {
        address: String,
        courier: { type: ObjectId, ref: 'User' },
        deliveredAt: Date,
        acknowledgedBy: String,
        acknowledgedAt: Date,
      },
      completedAt: Date,
    },
    idempotencyKey: { type: String, default: null },
  },
  { timestamps: true }
);

requestSchema.pre('validate', function checkQuantities() {
  const d = this.dispensing && this.dispensing.dispensedQuantityMl;
  if (d != null && this.approvedQuantityMl != null && d > this.approvedQuantityMl) {
    this.invalidate('dispensing.dispensedQuantityMl', 'Dispensed quantity cannot exceed the approved quantity');
  }
});

requestSchema.index({ status: 1, requestDate: -1 });
requestSchema.index({ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } });

baseToJSON(requestSchema);

module.exports = mongoose.model('Request', requestSchema);
