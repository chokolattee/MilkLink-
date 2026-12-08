const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const scheduleSchema = new Schema(
  {
    scheduleCode: { type: String, required: true, unique: true, immutable: true },
    donor: { type: ObjectId, ref: 'Donor', required: true, index: true },
    donorName: { type: String, required: true },
    contactNumber: { type: String, required: true },
    pickupAddress: { type: String, required: true, maxlength: 300 },
    pickupAt: { type: Date, required: true },
    outpost: { type: String, trim: true, maxlength: 100 },
    assignedPersonnel: { type: ObjectId, ref: 'User', default: null },
    status: { type: String, enum: statuses.scheduleStatuses, default: 'Requested' },
    donation: { type: ObjectId, ref: 'Donation', default: null },
    contactPerson: { type: String, maxlength: 150 },
    notes: { type: String, maxlength: 2000 },
    assignmentHistory: [
      { _id: false, personnel: { type: ObjectId, ref: 'User' }, by: { type: ObjectId, ref: 'User' }, at: { type: Date, default: Date.now } },
    ],
    rescheduleHistory: [
      { _id: false, from: Date, to: Date, reason: String, by: { type: ObjectId, ref: 'User' }, at: { type: Date, default: Date.now } },
    ],
    collectionConfirmation: {
      confirmedBy: { type: ObjectId, ref: 'User' },
      confirmedAt: Date,
      notes: String,
    },
    // Offline-queued requests carry an Idempotency-Key so a retry never makes a second schedule.
    idempotencyKey: { type: String, default: null },
  },
  { timestamps: true }
);

scheduleSchema.index({ pickupAt: 1, status: 1 });
scheduleSchema.index({ assignedPersonnel: 1, pickupAt: 1 });
scheduleSchema.index({ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } });

baseToJSON(scheduleSchema);

module.exports = mongoose.model('Schedule', scheduleSchema);
