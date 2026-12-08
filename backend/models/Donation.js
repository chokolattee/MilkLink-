const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const bagSchema = new Schema({
  bagCode: { type: String, required: true, trim: true, maxlength: 40 },
  volumeMl: { type: Number, required: true, min: 0 },
  collectionDate: { type: Date, required: true },
  donor: { type: ObjectId, ref: 'Donor', required: true },
  childId: { type: ObjectId, default: null }, // Donor.children._id
  label: { type: String, trim: true, maxlength: 200 },
  initialStorageStatus: { type: String, enum: statuses.inventoryStatuses, default: 'PendingScreening' },
});

const donationSchema = new Schema(
  {
    donationCode: { type: String, required: true, unique: true, immutable: true },
    donor: { type: ObjectId, ref: 'Donor', required: true, index: true },
    schedule: { type: ObjectId, ref: 'Schedule', default: null },
    collectionDate: { type: Date, required: true },
    collectionTime: { type: String, match: /^([01]\d|2[0-3]):[0-5]\d$/ },
    collectionOutpost: { type: String, trim: true, maxlength: 100 },
    totalVolumeMl: { type: Number, default: 0, min: 0 },
    bagCount: { type: Number, default: 0, min: 0 },
    collectionStatus: { type: String, enum: statuses.collectionStatuses, default: 'Recorded' },
    screeningStatus: { type: String, enum: statuses.screeningStatuses, default: 'Pending' },
    batches: [{ type: ObjectId, ref: 'MilkBatch' }],
    bags: { type: [bagSchema], default: [] },
    // Not named "collection": Mongoose reserves that path.
    collectionDetails: {
      pickupPersonnel: { type: ObjectId, ref: 'User' },
      location: { type: String, trim: true, maxlength: 200 },
      bloodSampleStatus: { type: String, enum: ['NotRequired', 'Pending', 'Collected', 'Submitted'], default: 'Pending' },
      signedWaiver: { type: ObjectId, ref: 'File', default: null },
      notes: { type: String, maxlength: 2000 },
      recordedBy: { type: ObjectId, ref: 'User' },
      recordedAt: { type: Date, default: Date.now },
    },
    statusHistory: { type: [statusHistorySchema], default: [] },
    idempotencyKey: { type: String, default: null },
  },
  { timestamps: true }
);

// Totals always derive from the individual measured bags.
donationSchema.pre('validate', function deriveTotals() {
  const codes = new Set();
  for (const bag of this.bags) {
    if (codes.has(bag.bagCode)) this.invalidate('bags', `Duplicate bag code ${bag.bagCode}`);
    codes.add(bag.bagCode);
  }
  this.bagCount = this.bags.length;
  this.totalVolumeMl = this.bags.reduce((sum, b) => sum + (b.volumeMl || 0), 0);
});

donationSchema.index({ 'bags.bagCode': 1 }, { unique: true, partialFilterExpression: { 'bags.bagCode': { $exists: true } } });
donationSchema.index({ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } });
donationSchema.index({ collectionDate: -1, collectionOutpost: 1 });

baseToJSON(donationSchema);

module.exports = mongoose.model('Donation', donationSchema);
