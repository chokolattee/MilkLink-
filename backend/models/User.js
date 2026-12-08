const mongoose = require('mongoose');
const { Schema, ObjectId, optionalEmail, baseToJSON } = require('./common');
const { roles } = require('../config/contracts');

const acceptanceSchema = new Schema({ version: String, acceptedAt: Date }, { _id: false });

const userSchema = new Schema(
  {
    fullName: { type: String, required: true, trim: true, maxlength: 150 },
    username: { type: String, required: true, unique: true, lowercase: true, trim: true, match: /^[a-z0-9._-]{4,40}$/ },
    passwordHash: { type: String, required: true, select: false },
    email: optionalEmail,
    contactNumber: { type: String, trim: true, maxlength: 20 },
    role: { type: String, enum: roles.roles, required: true },
    accountStatus: { type: String, enum: roles.accountStatuses, default: 'PendingActivation' },
    profileImage: { type: ObjectId, ref: 'File', default: null },

    mustChangePassword: { type: Boolean, default: true },
    tempPasswordExpiresAt: { type: Date, default: null },
    termsAcceptance: { type: acceptanceSchema, default: null },
    privacyAcceptance: { type: acceptanceSchema, default: null },
    emailNotifications: {
      enabled: { type: Boolean, default: false },
      consentedAt: Date,
      withdrawnAt: Date,
    },

    // Staff scope. Admin and SuperAdmin bypass permission checks.
    permissions: [{ type: String, enum: roles.staffPermissions }],
    facilities: [{ type: String, trim: true, maxlength: 100 }],
    outposts: [{ type: String, trim: true, maxlength: 100 }],

    donor: { type: ObjectId, ref: 'Donor', default: null },
    recipient: { type: ObjectId, ref: 'Recipient', default: null },

    // Incremented to invalidate every issued access and refresh token.
    tokenVersion: { type: Number, default: 0, select: false },
    failedLoginCount: { type: Number, default: 0, select: false },
    lockUntil: { type: Date, default: null, select: false },
    lastLoginAt: Date,
    createdBy: { type: ObjectId, ref: 'User', default: null },
  },
  { timestamps: true }
);

userSchema.index({ role: 1, accountStatus: 1 });
userSchema.index({ email: 1 }, { sparse: true });

baseToJSON(userSchema, ['passwordHash', 'tokenVersion', 'failedLoginCount', 'lockUntil']);

module.exports = mongoose.model('User', userSchema);
