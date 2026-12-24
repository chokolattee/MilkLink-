const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');
const { qrPermanence } = require('../utils/qrPermanence');

// One laboratory test as entered by lab staff. MilkLink never fills in results.
const labTestSchema = new Schema(
  {
    name: { type: String, required: true, trim: true, maxlength: 120 },
    result: { type: String, enum: ['Passed', 'Failed'], required: true },
    reference: { type: String, trim: true, maxlength: 120 },
    testedAt: Date,
  },
  { _id: false }
);

const labStepSchema = new Schema(
  {
    result: { type: String, enum: statuses.labResults, default: 'Pending' },
    tests: { type: [labTestSchema], default: undefined },
    date: Date,
    notes: { type: String, maxlength: 2000 },
    recordedBy: { type: ObjectId, ref: 'User' },
  },
  { _id: false }
);

const processStepSchema = new Schema(
  {
    status: { type: String, enum: ['Pending', 'InProgress', 'Completed', 'Failed'], default: 'Pending' },
    date: Date,
    notes: { type: String, maxlength: 2000 },
    recordedBy: { type: ObjectId, ref: 'User' },
    // Pasteurization only: values staff read from the machine (not protocol defaults).
    machine: { type: String, trim: true, maxlength: 120 },
    startedAt: Date,
    completedAt: Date,
    parameters: {
      temperatureC: { type: Number, min: 0, max: 120 },
      holdMinutes: { type: Number, min: 0, max: 600 },
    },
  },
  { _id: false }
);

// A batch pools whole donation records chosen by staff. It is never split into
// bottles or bags: the batch itself is the pasteurized inventory unit, and
// traceability runs donor -> donation -> batch -> processing -> dispensing.
const milkBatchSchema = new Schema(
  {
    batchNumber: { type: String, required: true, unique: true, immutable: true },
    // Membership is fixed when the batch is created (batchService). Only a Draft
    // batch may be deleted, which frees its donations again.
    donations: [{ type: ObjectId, ref: 'Donation' }],
    // Every mother whose milk is in the batch, taken from the donations.
    donors: [{ type: ObjectId, ref: 'Donor' }],
    donationCount: { type: Number, default: 0, min: 0 },
    // Sum of the donations' actual collected volumes, computed by the server.
    totalVolumeMl: { type: Number, default: 0, min: 0 },
    // Volume ledger for dispensing (stage D only): available + reserved +
    // dispensed + discarded always equals totalVolumeMl once the batch is approved.
    availableVolumeMl: { type: Number, default: 0, min: 0 },
    reservedVolumeMl: { type: Number, default: 0, min: 0 },
    dispensedVolumeMl: { type: Number, default: 0, min: 0 },
    discardedVolumeMl: { type: Number, default: 0, min: 0 },
    // Pasteurized fridge the batch is kept in from pasteurization on.
    facility: { type: String, trim: true, maxlength: 100 },
    storageUnit: { type: String, trim: true, maxlength: 60 },
    assignedStaff: [{ type: ObjectId, ref: 'User' }],
    status: { type: String, enum: statuses.batchStatuses, default: 'Draft' },
    // Storage and processing stage of the batch's milk (statuses.json milkStages),
    // set by batchService on every step; null once the batch is Rejected.
    stage: { type: String, enum: [...statuses.milkStages, null], default: 'RawForPasteurization' },
    labStatus: { type: String, enum: statuses.labResults, default: 'Pending' },
    processingStatus: { type: String, enum: ['Pending', 'InProgress', 'Completed', 'Failed'], default: 'Pending' },
    approvalStatus: { type: String, enum: ['Pending', 'Approved', 'Rejected'], default: 'Pending' },
    processing: {
      prePasteurization: { type: labStepSchema, default: () => ({}) },
      pasteurization: { type: processStepSchema, default: () => ({}) },
      postPasteurization: { type: labStepSchema, default: () => ({}) },
      cooling: { type: processStepSchema, default: () => ({}) },
      finalApproval: {
        status: { type: String, enum: ['Pending', 'Approved', 'Rejected'], default: 'Pending' },
        approvedBy: { type: ObjectId, ref: 'User' },
        approvedAt: Date,
        notes: { type: String, maxlength: 2000 },
      },
    },
    // Shelf life set at final approval from the approved storage policy:
    // expirationDate = basisDate (pasteurization date) + shelfLifeMonths.
    // Older batches have only the expirationDate staff entered directly.
    expiration: {
      shelfLifeMonths: { type: Number, min: 0, default: null },
      basisDate: { type: Date, default: null },
      expirationDate: { type: Date, default: null },
      source: { type: String, enum: ['Policy', 'Entered', null], default: null },
    },
    statusHistory: { type: [statusHistorySchema], default: [] },
    notes: { type: String, maxlength: 2000 },
    createdBy: { type: ObjectId, ref: 'User' },
    // Batch QR token: random, never derived from the id or batch number. Set
    // once when the batch is created and kept for its whole lifecycle; edits
    // and status changes never replace it. Hidden from JSON; staff read it
    // through GET /batches/:id/qr.
    // Not marked immutable so legacy batches can receive one; the QR service
    // only ever sets it where it is missing.
    qrToken: { type: String, select: false },
    qrTokenIssuedAt: { type: Date },
  },
  { timestamps: true }
);

// Every new batch gets its QR token on creation. Existing batches keep theirs; legacy batches get one
// lazily on first request or from the migration script.
milkBatchSchema.pre('validate', function issueQrToken() {
  if (this.isNew && !this.qrToken) {
    this.qrToken = require('crypto').randomBytes(24).toString('base64url');
    this.qrTokenIssuedAt = new Date();
  }
});
// Rejects any save or update that would replace, clear or move the token.
milkBatchSchema.plugin(qrPermanence);

// Membership never changes after creation. A donation in two batches is
// prevented by the batch service's atomic claim (Donation.batch: null).
milkBatchSchema.pre('validate', function lockMembership() {
  if (!this.isNew && (this.isModified('donations') || this.isModified('donors') || this.isModified('totalVolumeMl'))) {
    this.invalidate('donations', 'Batch membership and total volume cannot be changed after the batch is created');
  }
  this.donationCount = this.donations.length;
});

milkBatchSchema.index({ status: 1, createdAt: -1 });
milkBatchSchema.index({ donations: 1 });
milkBatchSchema.index({ donors: 1 });
milkBatchSchema.index({ stage: 1, status: 1, availableVolumeMl: 1 });
milkBatchSchema.index({ qrToken: 1 }, { unique: true, partialFilterExpression: { qrToken: { $type: 'string' } } });

// The QR token is never part of the batch JSON.
baseToJSON(milkBatchSchema, ['qrToken']);

module.exports = mongoose.model('MilkBatch', milkBatchSchema);
