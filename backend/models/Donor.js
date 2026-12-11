const mongoose = require('mongoose');
const { Schema, ObjectId, optionalEmail, childSchema, computeAge, baseToJSON } = require('./common');
const { statuses, roles } = require('../config/contracts');

const donorSchema = new Schema(
  {
    donorCode: { type: String, required: true, unique: true, immutable: true },
    user: { type: ObjectId, ref: 'User', default: null },
    firstName: { type: String, required: true, trim: true, maxlength: 80 },
    middleName: { type: String, trim: true, maxlength: 80, default: '' },
    lastName: { type: String, required: true, trim: true, maxlength: 80 },
    dateOfBirth: { type: Date, required: true },
    contactNumber: { type: String, required: true, trim: true, maxlength: 20 },
    email: optionalEmail,
    address: {
      outsidePasig: { type: Boolean, default: false },
      houseNumber: { type: String, trim: true, maxlength: 100, default: '' },
      district: { type: String, trim: true, maxlength: 20, default: '' },
      street: { type: String, required: true, trim: true, maxlength: 200 },
      barangay: { type: String, required: true, trim: true, maxlength: 100 },
      city: { type: String, trim: true, maxlength: 100, default: 'Pasig City' },
    },
    // Extra pickup addresses the donor saved for hospital pickups. The registered
    // `address` above stays the profile address and is never overwritten by these.
    savedAddresses: {
      type: [
        new Schema({
          label: { type: String, trim: true, maxlength: 40, default: '' },
          contactPerson: { type: String, trim: true, maxlength: 150, required: true },
          contactNumber: { type: String, trim: true, maxlength: 20, required: true },
          houseNumber: { type: String, trim: true, maxlength: 100, default: '' },
          street: { type: String, trim: true, maxlength: 200, required: true },
          barangay: { type: String, trim: true, maxlength: 100, required: true },
          city: { type: String, trim: true, maxlength: 100, default: 'Pasig City' },
          landmark: { type: String, trim: true, maxlength: 200, default: '' },
        }, { timestamps: true }),
      ],
      default: [],
    },
    // Which pickup address is pre-selected: 'profile' (the registered address) or a savedAddresses id.
    defaultAddress: { type: String, default: 'profile' },
    donorType: { type: String, enum: statuses.donorTypes, required: true },
    eligibilityStatus: { type: String, enum: statuses.eligibilityStatuses, default: 'Pending' },
    eligibilityNotes: { type: String, maxlength: 2000, default: '' },
    verificationStatus: { type: String, enum: statuses.verificationStatuses, default: 'Unverified' },
    applicationDate: { type: Date, default: Date.now },
    children: { type: [childSchema], default: [] },
    accountStatus: { type: String, enum: roles.accountStatuses, default: 'PendingActivation' },
    latestApplication: { type: ObjectId, ref: 'DonorApplication', default: null },
    medicalAttachments: [{ type: ObjectId, ref: 'File' }],
    archivedAt: { type: Date, default: null },
    archivedBy: { type: ObjectId, ref: 'User', default: null },
  },
  { timestamps: true }
);

donorSchema.virtual('fullName').get(function fullName() {
  return [this.firstName, this.middleName, this.lastName].filter(Boolean).join(' ');
});
donorSchema.virtual('age').get(function age() {
  return computeAge(this.dateOfBirth);
});
donorSchema.virtual('donations', { ref: 'Donation', localField: '_id', foreignField: 'donor' });

donorSchema.index({ user: 1 }, { unique: true, partialFilterExpression: { user: { $type: 'objectId' } } });
donorSchema.index({ lastName: 1, firstName: 1, dateOfBirth: 1 });
donorSchema.index({ eligibilityStatus: 1, verificationStatus: 1 });

baseToJSON(donorSchema);

module.exports = mongoose.model('Donor', donorSchema);
