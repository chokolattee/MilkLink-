const crypto = require('crypto');
const jwt = require('jsonwebtoken');
const env = require('../config/env');
const { RefreshToken } = require('../models');
const ApiError = require('../utils/ApiError');

const ISSUER = 'milklink';
const API_AUDIENCE = 'milklink-api';
const APPLICANT_AUDIENCE = 'milklink-applicant';

function signAccessToken(user) {
  return jwt.sign({ sub: String(user._id), role: user.role, tv: user.tokenVersion }, env.jwt.accessSecret, {
    expiresIn: env.jwt.accessTtl,
    issuer: ISSUER,
    audience: API_AUDIENCE,
    algorithm: 'HS256',
  });
}

function verifyAccessToken(token) {
  return jwt.verify(token, env.jwt.accessSecret, { issuer: ISSUER, audience: API_AUDIENCE, algorithms: ['HS256'] });
}

function hashRefreshToken(token) {
  return crypto.createHmac('sha256', env.jwt.refreshSecret).update(token).digest('hex');
}

async function issueRefreshToken(user, { family, ip, userAgent } = {}) {
  const token = crypto.randomBytes(48).toString('base64url');
  await RefreshToken.create({
    user: user._id,
    tokenHash: hashRefreshToken(token),
    family: family || crypto.randomUUID(),
    tokenVersion: user.tokenVersion,
    expiresAt: new Date(Date.now() + env.jwt.refreshTtlDays * 24 * 60 * 60 * 1000),
    ip,
    userAgent,
  });
  return token;
}

/** user must be loaded with +tokenVersion. */
async function issueSession(user, meta) {
  return {
    accessToken: signAccessToken(user),
    refreshToken: await issueRefreshToken(user, meta),
    tokenType: 'Bearer',
    accessTokenExpiresIn: env.jwt.accessTtl,
  };
}

/**
 * Rotates a refresh token. Reusing a revoked token revokes its whole family,
 * because it means the token was copied.
 * Returns { record, newToken } where record.user is the user id.
 */
async function rotateRefreshToken(token, meta, loadUser) {
  if (typeof token !== 'string' || token.length < 20) throw ApiError.unauthenticated('Invalid refresh token');
  const record = await RefreshToken.findOne({ tokenHash: hashRefreshToken(token) });
  if (!record) throw ApiError.unauthenticated('Invalid refresh token');

  if (record.revokedAt) {
    await RefreshToken.updateMany({ family: record.family, revokedAt: null }, { $set: { revokedAt: new Date() } });
    throw ApiError.unauthenticated('Session revoked. Please log in again.');
  }
  if (record.expiresAt < new Date()) throw ApiError.unauthenticated('Session expired. Please log in again.');

  const user = await loadUser(record.user);
  if (!user || user.tokenVersion !== record.tokenVersion || ['Deactivated', 'Archived'].includes(user.accountStatus)) {
    record.revokedAt = new Date();
    await record.save();
    throw ApiError.unauthenticated('Session expired. Please log in again.');
  }

  const newToken = await issueRefreshToken(user, { family: record.family, ...meta });
  // Conditional update: only one concurrent refresh can win the rotation.
  const res = await RefreshToken.updateOne(
    { _id: record._id, revokedAt: null },
    { $set: { revokedAt: new Date(), replacedBy: hashRefreshToken(newToken) } }
  );
  if (res.modifiedCount !== 1) {
    await RefreshToken.updateMany({ family: record.family, revokedAt: null }, { $set: { revokedAt: new Date() } });
    throw ApiError.unauthenticated('Session revoked. Please log in again.');
  }
  return { user, session: { accessToken: signAccessToken(user), refreshToken: newToken, tokenType: 'Bearer', accessTokenExpiresIn: env.jwt.accessTtl } };
}

async function revokeRefreshToken(token) {
  if (typeof token !== 'string') return;
  await RefreshToken.updateOne({ tokenHash: hashRefreshToken(token), revokedAt: null }, { $set: { revokedAt: new Date() } });
}

async function revokeAllForUser(userId) {
  await RefreshToken.updateMany({ user: userId, revokedAt: null }, { $set: { revokedAt: new Date() } });
  // Close live sockets too. Required lazily: realtime itself depends on this module.
  // eslint-disable-next-line global-require
  require('./realtime').disconnectUser(String(userId));
}

// Short-lived token letting an applicant (no account yet) fetch their own signed PDF.
function signApplicantToken(kind, applicationId) {
  return jwt.sign({ kind, app: String(applicationId) }, env.jwt.accessSecret, {
    expiresIn: '24h',
    issuer: ISSUER,
    audience: APPLICANT_AUDIENCE,
    algorithm: 'HS256',
  });
}

function verifyApplicantToken(token, kind, applicationId) {
  try {
    const payload = jwt.verify(token, env.jwt.accessSecret, { issuer: ISSUER, audience: APPLICANT_AUDIENCE, algorithms: ['HS256'] });
    return payload.kind === kind && payload.app === String(applicationId);
  } catch {
    return false;
  }
}

module.exports = {
  signAccessToken,
  verifyAccessToken,
  issueSession,
  rotateRefreshToken,
  revokeRefreshToken,
  revokeAllForUser,
  signApplicantToken,
  verifyApplicantToken,
};
