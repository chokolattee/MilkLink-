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
    // Collector named by staff who has no MilkLink account. Only one of
    // assignedPersonnel and manualPersonnel is set at a time; no user account is created.
    manualPersonnel: {
      type: new Schema({
        fullName: { type: String, required: true, trim: true, maxlength: 150 },
        contactNumber: { type: String, trim: true, maxlength: 20 },
      }, { _id: false }),
      default: undefined,
    },
    status: { type: String, enum: statuses.scheduleStatuses, default: 'Requested' },
    donation: { type: ObjectId, ref: 'Donation', default: null },
    // Donor's estimated total volume when requesting. Not a collection record:
    // staff record the actual collected volume on the Donation, which stays the
    // only source of inventory volume.
    estimatedVolume: { type: Number, min: 0, default: null },
    estimatedVolumeUnit: { type: String, enum: [...statuses.volumeUnits, null], default: null },
    estimatedVolumeMl: { type: Number, min: 0, default: 0 },
    // Which registered child (Donor.children._id) this milk is for. Chosen by the donor
    // when they have several children; set automatically when they have exactly one.
    // Null on older records and when not known. Copied to the donation when staff record the collection.
    child: { type: ObjectId, default: null },
    contactPerson: { type: String, maxlength: 150 },
    notes: { type: String, maxlength: 2000 },
    assignmentHistory: [
      // personnel for an account; manualName/manualContact for a collector without one.
      { _id: false, personnel: { type: ObjectId, ref: 'User' }, manualName: String, manualContact: String, by: { type: ObjectId, ref: 'User' }, at: { type: Date, default: Date.now } },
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
