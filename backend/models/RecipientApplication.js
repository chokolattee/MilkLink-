const mongoose = require('mongoose');
const { Schema, ObjectId, statusHistorySchema, baseToJSON } = require('./common');
const { pdfStateSchema, reviewNoteSchema } = require('./DonorApplication');
const { statuses } = require('../config/contracts');

const recipientApplicationSchema = new Schema(
  {
    referenceNumber: { type: String, required: true, unique: true, immutable: true },
    submissionKey: { type: String, required: true, unique: true, immutable: true },
    recipient: { type: ObjectId, ref: 'Recipient', required: true, immutable: true },
    language: { type: String, enum: ['en', 'tl'], default: 'en', immutable: true },

    guardian: {
      type: new Schema(
        {
          firstName: String,
          middleName: String,
          lastName: String,
          relationship: String,
          contactNumber: String,
          email: String,
          residesInPasig: Boolean,
          houseNumber: String,
          street: String,
          district: String,
          barangay: String,
          city: String,
          province: String,
        },
        { _id: false }
      ),
      required: true,
      immutable: true,
    },
    child: {
      type: new Schema(
        { name: String, dateOfBirth: Date, sex: String, birthWeightKg: Number, gestationWeeks: Number },
        { _id: false }
      ),
      required: true,
      immutable: true,
    },

    feedingMethod: { type: String, required: true, immutable: true },
    feedingMethodOther: { type: String, default: null, immutable: true },
    motherProducingMilk: { type: Boolean, required: true, immutable: true },
    hospitalAdmitted: { type: Boolean, required: true, immutable: true },
    hospitalName: { type: String, default: null, immutable: true },
    healthcareRecommended: { type: Boolean, required: true, immutable: true },
    reasons: { type: [String], required: true, immutable: true },
    reasonOther: { type: String, default: null, immutable: true },
    whenNeeded: { type: String, required: true, immutable: true },

    supportingDocuments: {
      type: new Schema(
        {
          prescription: [{ type: ObjectId, ref: 'File' }],
          clinicalAbstract: [{ type: ObjectId, ref: 'File' }],
          others: [{ type: ObjectId, ref: 'File' }],
        },
        { _id: false }
      ),
      default: () => ({}),
      immutable: true,
    },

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

    status: { type: String, enum: statuses.applicationStatuses, default: 'Submitted' },
    statusHistory: { type: [statusHistorySchema], default: [] },
    reviewNotes: { type: [reviewNoteSchema], default: [] },
    reviewedBy: { type: ObjectId, ref: 'User', default: null },
    reviewedAt: { type: Date, default: null },
    pdf: { type: pdfStateSchema, default: () => ({}) },
    previousApplication: { type: ObjectId, ref: 'RecipientApplication', default: null },
    // Milk request created when this application was approved. The milk
    // assessment itself is stored on Recipient.assessment.
    generatedRequest: { type: ObjectId, ref: 'Request', default: null },
  },
  { timestamps: true }
);

recipientApplicationSchema.index({ status: 1, submittedAt: -1 });
recipientApplicationSchema.index({ recipient: 1, submittedAt: -1 });

baseToJSON(recipientApplicationSchema, ['submissionKey']);

module.exports = mongoose.model('RecipientApplication', recipientApplicationSchema);
