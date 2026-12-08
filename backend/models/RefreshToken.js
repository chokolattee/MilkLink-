const mongoose = require('mongoose');
const { Schema, ObjectId } = require('./common');

// Only the HMAC of a refresh token is stored. Tokens rotate on every use;
// reuse of a revoked token revokes the whole family (stolen-token detection).
const refreshTokenSchema = new Schema(
  {
    user: { type: ObjectId, ref: 'User', required: true, index: true },
    tokenHash: { type: String, required: true, unique: true },
    family: { type: String, required: true, index: true },
    tokenVersion: { type: Number, required: true },
    expiresAt: { type: Date, required: true },
    revokedAt: { type: Date, default: null },
    replacedBy: { type: String, default: null },
    ip: String,
    userAgent: { type: String, maxlength: 300 },
  },
  { timestamps: true }
);

refreshTokenSchema.index({ expiresAt: 1 }, { expireAfterSeconds: 0 });

module.exports = mongoose.model('RefreshToken', refreshTokenSchema);
