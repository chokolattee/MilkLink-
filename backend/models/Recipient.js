const mongoose = require('mongoose');
const { Schema, ObjectId, optionalEmail, computeAge, baseToJSON } = require('./common');
const { statuses, roles } = require('../config/contracts');

const guardianSchema = new Schema(
  {
    firstName: { type: String, required: true, trim: true, maxlength: 80 },
    middleName: { type: String, required: true, trim: true, maxlength: 80 },
    lastName: { type: String, required: true, trim: true, maxlength: 80 },
    relationship: { type: String, required: true, trim: true, maxlength: 60 },
    contactNumber: { type: String, required: true, trim: true, maxlength: 20 },
    email: optionalEmail,
    residesInPasig: { type: Boolean, required: true },
    houseNumber: { type: String, trim: true, maxlength: 100, default: '' },
    street: { type: String, required: true, trim: true, maxlength: 200 },
    district: { type: String, trim: true, maxlength: 20, default: '' },
    barangay: { type: String, trim: true, maxlength: 100, default: '' },
    city: { type: String, trim: true, maxlength: 100, default: '' },
    province: { type: String, trim: true, maxlength: 100, default: '' },
  },
  { _id: false }
);

const assessmentSchema = new Schema(
  {
    // Total milk requirement for the period, in mL.
    assessedQuantityMl: { type: Number, min: 0 },
    // Milk requirement as entered from the submitted documents at application
    // approval (older assessments have only the total and period).
    volume: { type: Number, min: 0 },
    volumeUnit: { type: String, enum: ['mL', 'L', null], default: null },
    frequency: { type: String, enum: ['PerDay', 'PerFeeding', 'Other', null], default: null },
    frequencyOther: { type: String, trim: true, maxlength: 200 },
    feedingsPerDay: { type: Number, min: 1, max: 24 },
    dailyVolumeMl: { type: Number, min: 0 },
    durationDays: { type: Number, min: 1 },
    periodStart: Date,
    periodEnd: Date,
    notes: { type: String, maxlength: 2000 },
    assessedBy: { type: ObjectId, ref: 'User' },
    assessedAt: Date,
  },
  { _id: false }
);

const recipientSchema = new Schema(
  {
    recipientCode: { type: String, required: true, unique: true, immutable: true },
    user: { type: ObjectId, ref: 'User', default: null },
    guardian: { type: guardianSchema, required: true },
    child: {
      name: { type: String, required: true, trim: true, maxlength: 150 },
      dateOfBirth: { type: Date, required: true },
      sex: { type: String, enum: ['Male', 'Female'], required: true },
      birthWeightKg: { type: Number, required: true, min: 0.2, max: 8 },
      gestationWeeks: { type: Number, required: true, min: 20, max: 45 },
    },
    registrationDate: { type: Date, default: Date.now },
    status: { type: String, enum: statuses.recipientStatuses, default: 'Pending' },
    accountStatus: { type: String, enum: roles.accountStatuses, default: 'PendingActivation' },
    latestRequest: { type: ObjectId, ref: 'Request', default: null },
    latestRequestStatus: { type: String, enum: [...statuses.requestStatuses, null], default: null },
    application: { type: ObjectId, ref: 'RecipientApplication', default: null },
    signedPdf: { type: ObjectId, ref: 'File', default: null },
    supportingDocuments: [{ type: ObjectId, ref: 'File' }],
    assessment: { type: assessmentSchema, default: null },
    assessmentHistory: { type: [assessmentSchema], default: [] },
    archivedAt: { type: Date, default: null },
    archivedBy: { type: ObjectId, ref: 'User', default: null },
  },
  { timestamps: true }
);

recipientSchema.virtual('childAge').get(function childAge() {
  return computeAge(this.child && this.child.dateOfBirth);
});
recipientSchema.virtual('guardianFullName').get(function guardianFullName() {
  const g = this.guardian || {};
  return [g.firstName, g.middleName, g.lastName].filter(Boolean).join(' ');
});

recipientSchema.index({ user: 1 }, { unique: true, partialFilterExpression: { user: { $type: 'objectId' } } });
recipientSchema.index({ 'child.name': 1, 'child.dateOfBirth': 1 });
recipientSchema.index({ status: 1 });

baseToJSON(recipientSchema);

module.exports = mongoose.model('Recipient', recipientSchema);
