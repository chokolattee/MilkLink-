const mongoose = require('mongoose');
const { Schema, ObjectId, childSchema, statusHistorySchema, baseToJSON } = require('./common');
const { statuses } = require('../config/contracts');

// Signed submission snapshot. Fields marked immutable can never change after
// creation, so later profile edits cannot alter the official record.
const pdfStateSchema = new Schema(
  {
    status: { type: String, enum: ['Pending', 'Generating', 'Generated', 'Failed'], default: 'Pending' },
    file: { type: ObjectId, ref: 'File', default: null },
    generatedAt: Date,
    attempts: { type: Number, default: 0 },
    lastError: { type: String, maxlength: 500, default: null },
    lockedAt: Date,
  },
  { _id: false }
);

/** One staff correction to a manually encoded laboratory result. */
const screeningEditSchema = new Schema(
  {
    by: { type: ObjectId, ref: 'User', required: true },
    at: { type: Date, default: Date.now },
    // Previous values of the fields that changed, kept for traceability.
    previous: { type: Schema.Types.Mixed },
    reason: { type: String, maxlength: 500 },
  },
  { _id: false }
);

/**
 * A laboratory result encoded manually by authorized staff (no OCR). The
 * laboratory document stays attached for reference and verification.
 */
const screeningResultSchema = new Schema({
  test: { type: String, required: true, trim: true, maxlength: 150 },
  result: { type: String, enum: statuses.labResults, required: true },
  date: { type: Date, required: true },
  notes: { type: String, maxlength: 1000 },
  laboratory: { type: String, trim: true, maxlength: 150 },
  labReference: { type: String, trim: true, maxlength: 100 },
  document: { type: ObjectId, ref: 'File' },
  recordedBy: { type: ObjectId, ref: 'User', required: true },
  recordedAt: { type: Date, default: Date.now },
  updatedBy: { type: ObjectId, ref: 'User' },
  updatedAt: { type: Date },
  edits: { type: [screeningEditSchema], default: [] },
});

const reviewNoteSchema = new Schema({
  note: { type: String, required: true, maxlength: 2000 },
  by: { type: ObjectId, ref: 'User', required: true },
  at: { type: Date, default: Date.now },
});

const donorApplicationSchema = new Schema(
  {
    referenceNumber: { type: String, required: true, unique: true, immutable: true },
    submissionKey: { type: String, required: true, unique: true, immutable: true },
    donor: { type: ObjectId, ref: 'Donor', required: true, immutable: true },
    language: { type: String, enum: ['en', 'tl'], default: 'en', immutable: true },

    personal: {
      type: new Schema(
        {
          firstName: String,
          middleName: String,
          lastName: String,
          email: String,
          dateOfBirth: Date,
          contactNumber: String,
          address: { outsidePasig: Boolean, houseNumber: String, street: String, district: String, barangay: String, city: String },
          donorType: String,
        },
        { _id: false }
      ),
      required: true,
      immutable: true,
    },
    children: { type: [childSchema], immutable: true },
    answers: {
      type: new Schema(
        { interview: Schema.Types.Mixed, medicalHistory: Schema.Types.Mixed, childHealth: Schema.Types.Mixed },
        { _id: false }
      ),
      required: true,
      immutable: true,
    },
    labDocuments: { type: [{ type: ObjectId, ref: 'File' }], immutable: true },
    consent: {
      type: new Schema(
        {
          informationAccuracy: Boolean,
          dataPrivacy: Boolean,
          acknowledgment: Boolean,
          termsAccepted: Boolean,
          printedName: String,
          signature: { type: ObjectId, ref: 'File' },
          version: String,
          acceptedAt: Date,
        },
        { _id: false }
      ),
      required: true,
      immutable: true,
    },
    submittedAt: { type: Date, default: Date.now, immutable: true },

    // Mutable review data.
    screeningResults: { type: [screeningResultSchema], default: [] },
    reviewNotes: { type: [reviewNoteSchema], default: [] },
    status: { type: String, enum: statuses.applicationStatuses, default: 'Submitted' },
    statusHistory: { type: [statusHistorySchema], default: [] },
    reviewedBy: { type: ObjectId, ref: 'User', default: null },
    reviewedAt: { type: Date, default: null },
    pdf: { type: pdfStateSchema, default: () => ({}) },
    previousApplication: { type: ObjectId, ref: 'DonorApplication', default: null },
  },
  { timestamps: true }
);

donorApplicationSchema.index({ status: 1, submittedAt: -1 });
donorApplicationSchema.index({ donor: 1, submittedAt: -1 });

baseToJSON(donorApplicationSchema, ['submissionKey']);

module.exports = mongoose.model('DonorApplication', donorApplicationSchema);
module.exports.pdfStateSchema = pdfStateSchema;
module.exports.reviewNoteSchema = reviewNoteSchema;
