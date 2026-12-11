const mongoose = require('mongoose');
const { Schema, ObjectId, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const scheduleSchema = new Schema(
  {
    scheduleCode: { type: String, required: true, unique: true, immutable: true },
    donor: { type: ObjectId, ref: 'Donor', required: true, index: true },
    donorName: { type: String, required: true },
    contactNumber: { type: String, required: true },
    // Pickup: the Human Milk Bank team collects at pickupAddress.
    // DropOff: the donor brings milk to `outpost`; pickupAddress then holds the outpost address.
    // Records created before this field existed are pickups (the default).
    collectionMethod: { type: String, enum: statuses.collectionMethods, default: 'Pickup' },
    pickupAddress: { type: String, required: true, maxlength: 300 },
    // Copy of the address the donor picked for a pickup, taken when the request is made,
    // so later edits to the donor's address book never change a submitted request.
    pickupAddressSnapshot: {
      type: new Schema({
        source: { type: String }, // 'profile' or the saved address id
        label: String,
        contactPerson: String,
        contactNumber: String,
        houseNumber: String,
        street: String,
        barangay: String,
        city: String,
        landmark: String,
      }, { _id: false }),
      default: undefined,
    },
    pickupAt: { type: Date, required: true },
    outpost: { type: String, trim: true, maxlength: 100 },
    assignedPersonnel: { type: ObjectId, ref: 'User', default: null },
    status: { type: String, enum: statuses.scheduleStatuses, default: 'Requested' },
    donation: { type: ObjectId, ref: 'Donation', default: null },
    // Donor's estimate when requesting. Not a collection record: staff record the
    // measured bags on the Donation, which stays the only source of collected volume.
    estimatedBags: [
      { _id: false, volumeMl: { type: Number, min: 1, max: 5000, required: true }, label: { type: String, trim: true, maxlength: 100 } },
    ],
    estimatedVolumeMl: { type: Number, min: 0, default: 0 },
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
