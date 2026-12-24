const mongoose = require('mongoose');
const { Schema, ObjectId, optionalEmail, baseToJSON } = require('./common');
const { roles } = require('../config/contracts');
const { ALL_GRANTS, grantList } = require('../utils/permissions');
const { REPORTS, REPORT_ACTION_KEYS } = require('../utils/reportRules');
const { qrPermanence } = require('../utils/qrPermanence');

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

    // Staff and Admin scope: module keys ("donors") and actions ("donors:edit")
    // from shared/contracts/permissions.json. Only SuperAdmin bypasses checks.
    // Old module-level names (roles.staffPermissions) stay valid until
    // scripts/migrate-permissions.js converts them.
    permissions: [{ type: String, enum: [...ALL_GRANTS, ...roles.staffPermissions] }],
    // 2 = permissions use the module/action format. Missing on accounts the
    // migration has not converted yet; those are read as their migrated set.
    // No default on purpose: a default would mark unconverted accounts as converted.
    permissionsVersion: { type: Number },
    // Per-report actions assigned to this Staff or Admin account. Legacy
    // reports/actions fields remain for accounts assigned before this schema.
    reportAccess: {
      type: new Schema(
        {
          reports: [{ type: String, trim: true, maxlength: 60 }],
          actions: [{ type: String, trim: true, maxlength: 30 }],
          assignments: {
            type: [
              {
                key: { type: String, enum: REPORTS.map((report) => report.key), required: true },
                actions: [{ type: String, enum: REPORT_ACTION_KEYS }],
              },
            ],
            default: undefined,
          },
          updatedAt: Date,
          updatedBy: { type: ObjectId, ref: 'User' },
        },
        { _id: false }
      ),
      default: undefined,
    },
    facilities: [{ type: String, trim: true, maxlength: 100 }],
    outposts: [{ type: String, trim: true, maxlength: 100 }],

    donor: { type: ObjectId, ref: 'Donor', default: null },
    recipient: { type: ObjectId, ref: 'Recipient', default: null },
    // Profile QR code: a random, non-guessable token (never an id or personal
    // data). Only the owner reads it; staff resolve it through an authorized lookup.
    qrToken: { type: String, default: null, select: false },
    qrTokenIssuedAt: { type: Date, default: null },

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
userSchema.index({ qrToken: 1 }, { unique: true, partialFilterExpression: { qrToken: { $type: 'string' } } });

// The profile QR token is issued once, when a donor or recipient account is
// created, and never replaced. Accounts linked to a profile later (and legacy
// accounts) get theirs on first request through a fill-only update.
userSchema.pre('validate', function issueProfileQrToken() {
  if (this.isNew && !this.qrToken && (this.donor || this.recipient)) {
    this.qrToken = require('crypto').randomBytes(24).toString('base64url');
    this.qrTokenIssuedAt = new Date();
  }
});
userSchema.plugin(qrPermanence);

baseToJSON(userSchema, ['passwordHash', 'tokenVersion', 'failedLoginCount', 'lockUntil', 'qrToken']);

// The apps and User Management always see the effective module/action grants,
// also for accounts the permission migration has not converted yet.
const jsonOptions = userSchema.get('toJSON');
userSchema.set('toJSON', {
  ...jsonOptions,
  transform(doc, ret) {
    jsonOptions.transform(doc, ret);
    ret.permissions = ['Staff', 'Admin'].includes(ret.role) ? grantList(doc) : [];
    delete ret.permissionsVersion;
    return ret;
  },
});

module.exports = mongoose.model('User', userSchema);
