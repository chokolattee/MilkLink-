const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');
const { qrPermanence } = require('../utils/qrPermanence');

// One collected donation is one total-volume inventory record. There are no
// bag, bottle or portion records: the donation itself carries its storage
// place, its Stage A-D (`milkStage`, statuses.json milkStages, the only
// inventory stage) and its movement history.
//
//   A RawAwaitingDonorScreening   raw milk, donor screening not yet confirmed
//   B RawForPasteurization        raw milk from a Qualified donor, awaiting pasteurization
//   C PasteurizedAwaitingCulture  pasteurized in its batch, awaiting culture results and approval
//   D PasteurizedForDispensing    batch approved; dispensed through its batch
//
// `donationStage` (statuses.json donationStages) is the donor-facing progress
// label shown in the donor portal; it never decides inventory eligibility.
// Only services change milkStage, and every change writes one movement entry.

const movementSchema = new Schema(
  {
    activity: {
      type: String,
      enum: ['Stored', 'VolumeCorrected', 'StageChanged', 'AddedToBatch', 'RemovedFromBatch', 'Pasteurized', 'Released', 'Depleted', 'Discarded'],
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
  },
  { _id: false }
);

const donationSchema = new Schema(
  {
    donationCode: { type: String, required: true, unique: true, immutable: true },
    donor: { type: ObjectId, ref: 'Donor', required: true, index: true, immutable: true },
    schedule: { type: ObjectId, ref: 'Schedule', default: null },
    collectionDate: { type: Date, required: true },
    collectionTime: { type: String, match: /^([01]\d|2[0-3]):[0-5]\d$/ },
    collectionOutpost: { type: String, trim: true, maxlength: 100 },
    // The donor's own estimate, copied from the pickup request. Never used for
    // inventory or batch totals.
    estimatedVolume: { type: Number, min: 0, default: null },
    estimatedVolumeUnit: { type: String, enum: [...statuses.volumeUnits, null], default: null },
    estimatedVolumeMl: { type: Number, min: 0, default: null },
    // Actual total collected volume recorded by staff (e.g. 1.2 L) and its
    // canonical mL value: the only basis for inventory and batch volumes.
    totalVolume: { type: Number, required: true, min: 0 },
    volumeUnit: { type: String, enum: statuses.volumeUnits, required: true },
    totalVolumeMl: { type: Number, required: true, min: 0 },
    childId: { type: ObjectId, default: null }, // Donor.children._id, when known
    donationStage: { type: String, enum: statuses.donationStages, required: true, index: true },
    // ---------- inventory ----------
    milkStage: { type: String, enum: [...statuses.milkStages, null], default: 'RawAwaitingDonorScreening', index: true },
    // InStock: held in its stage. Discarded: not usable. Depleted: its batch was fully dispensed.
    inventoryState: { type: String, enum: statuses.inventoryStates, default: 'InStock', index: true },
    facility: { type: String, trim: true, maxlength: 100 },
    storageUnit: { type: String, trim: true, maxlength: 60 },
    storageDate: { type: Date, default: null },
    // Raw-milk expiration from the configured policy (RAW_MILK_SHELF_LIFE_DAYS), if any.
    rawExpirationDate: { type: Date, default: null },
    // The one batch this whole donation went into. Set once by batchService;
    // cleared only when a Draft batch is deleted.
    batch: { type: ObjectId, ref: 'MilkBatch', default: null, index: true },
    assignedPersonnel: [{ type: ObjectId, ref: 'User' }],
    movements: { type: [movementSchema], default: [] },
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
    // Every donationStage change: who, when, from, to and why.
    stageHistory: { type: [statusHistorySchema], default: [] },
    // Donation QR token: random, never derived from the id, code or donor.
    // Issued once on creation and never replaced (qrPermanence). Hidden from JSON.
    qrToken: { type: String, select: false },
    qrTokenIssuedAt: { type: Date },
    idempotencyKey: { type: String, default: null },
  },
  { timestamps: true }
);

donationSchema.pre('validate', function issueQrToken() {
  if (this.isNew && !this.qrToken) {
    this.qrToken = require('crypto').randomBytes(24).toString('base64url');
    this.qrTokenIssuedAt = new Date();
  }
});
donationSchema.plugin(qrPermanence);

// Volume is locked once processing starts (the donation is in a batch or past
// stage B). Corrections before that go through donationService.correctVolume.
donationSchema.pre('validate', function lockVolume() {
  if (this.isNew) return;
  const volumeChanged = ['totalVolume', 'volumeUnit', 'totalVolumeMl'].some((f) => this.isModified(f));
  if (!volumeChanged) return;
  const locked = Boolean(this.batch) || this.inventoryState !== 'InStock' || !['RawAwaitingDonorScreening', 'RawForPasteurization'].includes(this.milkStage);
  if (locked) this.invalidate('totalVolume', 'The collected volume cannot be changed once processing has started');
});

donationSchema.index({ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } });
donationSchema.index({ collectionDate: -1, collectionOutpost: 1 });
donationSchema.index({ milkStage: 1, inventoryState: 1, batch: 1 });
donationSchema.index({ storageUnit: 1, inventoryState: 1 });
donationSchema.index({ qrToken: 1 }, { unique: true, partialFilterExpression: { qrToken: { $type: 'string' } } });

baseToJSON(donationSchema, ['qrToken']);

module.exports = mongoose.model('Donation', donationSchema);
