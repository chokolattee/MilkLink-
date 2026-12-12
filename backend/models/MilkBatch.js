const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

const { MAX_BOTTLES, MAX_BOTTLE_ML } = require('../utils/batchRules');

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

const bottleSchema = new Schema({
  bottleNumber: { type: Number, required: true, min: 1, max: MAX_BOTTLES },
  volumeMl: { type: Number, required: true, min: 0, max: MAX_BOTTLE_ML },
  bags: [
    {
      _id: false,
      donation: { type: ObjectId, ref: 'Donation', required: true },
      bagCode: { type: String, required: true },
      volumeMl: { type: Number, required: true, min: 0 },
    },
  ],
});

const milkBatchSchema = new Schema(
  {
    batchNumber: { type: String, required: true, unique: true, immutable: true },
    bottles: {
      type: [bottleSchema],
      default: [],
      validate: { validator: (v) => v.length <= MAX_BOTTLES, message: `A batch holds at most ${MAX_BOTTLES} bottles` },
    },
    bottleCount: { type: Number, default: 0 },
    totalVolumeMl: { type: Number, default: 0, min: 0 },
    donations: [{ type: ObjectId, ref: 'Donation' }],
    assignedStaff: [{ type: ObjectId, ref: 'User' }],
    status: { type: String, enum: statuses.batchStatuses, default: 'Draft' },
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
    statusHistory: { type: [statusHistorySchema], default: [] },
    notes: { type: String, maxlength: 2000 },
    createdBy: { type: ObjectId, ref: 'User' },
  },
  { timestamps: true }
);

// Enforces bottle limits and prevents a bag from appearing twice in the batch.
// Cross-batch duplicates and screening clearance are enforced in the batch service (Phase 6).
milkBatchSchema.pre('validate', function enforceLimits() {
  const bagCodes = new Set();
  const bottleNumbers = new Set();
  let total = 0;
  for (const bottle of this.bottles) {
    if (bottleNumbers.has(bottle.bottleNumber)) this.invalidate('bottles', `Duplicate bottle number ${bottle.bottleNumber}`);
    bottleNumbers.add(bottle.bottleNumber);
    for (const bag of bottle.bags) {
      if (bagCodes.has(bag.bagCode)) this.invalidate('bottles', `Bag ${bag.bagCode} is assigned twice`);
      bagCodes.add(bag.bagCode);
    }
    total += bottle.volumeMl;
  }
  this.bottleCount = this.bottles.length;
  this.totalVolumeMl = total;
});

milkBatchSchema.index({ 'bottles.bags.bagCode': 1 }, { unique: true, partialFilterExpression: { 'bottles.bags.bagCode': { $exists: true } } });
milkBatchSchema.index({ status: 1, createdAt: -1 });

baseToJSON(milkBatchSchema);

module.exports = mongoose.model('MilkBatch', milkBatchSchema);
module.exports.MAX_BOTTLES = MAX_BOTTLES;
module.exports.MAX_BOTTLE_ML = MAX_BOTTLE_ML;
