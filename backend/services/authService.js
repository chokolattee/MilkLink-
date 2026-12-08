const { User } = require('../models');
const ApiError = require('../utils/ApiError');
const { hashPassword, verifyPassword, burnVerifyTime, passwordProblems } = require('../utils/passwords');
const { needsActivation } = require('../utils/permissions');
const { legal } = require('../config/contracts');
const tokens = require('./tokenService');
const audit = require('./auditService');

const MAX_FAILED_LOGINS = 5;
const LOCK_MINUTES = 15;
const INVALID = 'Invalid username or password';

const loadAuthUser = (id) => User.findById(id).select('+tokenVersion');

function sessionUser(user) {
  return { ...user.toJSON(), activationRequired: needsActivation(user) };
}

async function login({ username, password }, req, meta) {
  const user = await User.findOne({ username: String(username).toLowerCase().trim() }).select(
    '+passwordHash +tokenVersion +failedLoginCount +lockUntil'
  );
  if (!user) {
    await burnVerifyTime(password);
    await audit.log({ req, action: 'auth.login_failed', details: { reason: 'unknown_username' } });
    throw ApiError.unauthenticated(INVALID);
  }
  if (user.lockUntil && user.lockUntil > new Date()) {
    throw new ApiError(429, 'ACCOUNT_LOCKED', 'Too many failed attempts. Try again later.');
  }

  const ok = await verifyPassword(user.passwordHash, password);
  if (!ok) {
    user.failedLoginCount = (user.failedLoginCount || 0) + 1;
    if (user.failedLoginCount >= MAX_FAILED_LOGINS) {
      user.lockUntil = new Date(Date.now() + LOCK_MINUTES * 60 * 1000);
      user.failedLoginCount = 0;
    }
    await user.save();
    await audit.log({ req, actor: user, action: 'auth.login_failed', entityType: 'User', entityId: user._id, details: { reason: 'bad_password' } });
    throw ApiError.unauthenticated(INVALID);
  }

  if (['Deactivated', 'Archived'].includes(user.accountStatus)) {
    throw ApiError.forbidden('This account is not active. Contact the Human Milk Bank.');
  }
  if (user.mustChangePassword && user.tempPasswordExpiresAt && user.tempPasswordExpiresAt < new Date()) {
    throw new ApiError(401, 'TEMP_PASSWORD_EXPIRED', 'Your temporary password has expired. Contact the Human Milk Bank for a new one.');
  }

  user.failedLoginCount = 0;
  user.lockUntil = null;
  user.lastLoginAt = new Date();
  await user.save();

  const session = await tokens.issueSession(user, meta);
  await audit.log({ req, actor: user, action: 'auth.login', entityType: 'User', entityId: user._id });
  return { ...session, user: sessionUser(user) };
}

async function refresh(refreshToken, meta) {
  const { user, session } = await tokens.rotateRefreshToken(refreshToken, meta, loadAuthUser);
  return { ...session, user: sessionUser(user) };
}

async function logout(req, refreshToken, { allDevices = false } = {}) {
  if (allDevices) {
    await User.updateOne({ _id: req.user._id }, { $inc: { tokenVersion: 1 } });
    await tokens.revokeAllForUser(req.user._id);
  } else {
    await tokens.revokeRefreshToken(refreshToken);
  }
  await audit.log({ req, action: allDevices ? 'auth.logout_all' : 'auth.logout', entityType: 'User', entityId: req.user._id });
}

/** Changes the password, ends every other session, and returns a fresh session. */
async function changePassword(req, { currentPassword, newPassword }, meta) {
  const user = await User.findById(req.user._id).select('+passwordHash +tokenVersion');
  if (!(await verifyPassword(user.passwordHash, currentPassword))) {
    throw ApiError.badRequest('Current password is incorrect');
  }
  const problems = passwordProblems(newPassword, { username: user.username });
  if (problems.length) throw ApiError.badRequest(`Password needs: ${problems.join(', ')}`);
  if (await verifyPassword(user.passwordHash, newPassword)) {
    throw ApiError.badRequest('New password must differ from the current password');
  }

  const wasTemporary = user.mustChangePassword;
  user.passwordHash = await hashPassword(newPassword);
  user.mustChangePassword = false;
  user.tempPasswordExpiresAt = null;
  user.tokenVersion += 1;
  if (!needsActivation(user) && user.accountStatus === 'PendingActivation') user.accountStatus = 'Active';
  await user.save();
  await syncProfileAccountStatus(user);
  await tokens.revokeAllForUser(user._id);

  await audit.log({ req, actor: user, action: wasTemporary ? 'auth.temp_password_changed' : 'auth.password_changed', entityType: 'User', entityId: user._id });
  const session = await tokens.issueSession(user, meta);
  return { ...session, user: sessionUser(user) };
}

/** Records Terms and Privacy acceptance; email consent is separate and optional. */
async function acceptLegal(req, { termsVersion, privacyVersion, emailConsent }) {
  if (termsVersion !== legal.termsVersion || privacyVersion !== legal.privacyVersion) {
    throw ApiError.conflict('The Terms or Privacy Notice changed. Reload and review the current version.', {
      termsVersion: legal.termsVersion,
      privacyVersion: legal.privacyVersion,
    });
  }
  const user = await User.findById(req.user._id);
  const now = new Date();
  user.termsAcceptance = { version: termsVersion, acceptedAt: now };
  user.privacyAcceptance = { version: privacyVersion, acceptedAt: now };
  if (typeof emailConsent === 'boolean') applyEmailConsent(user, emailConsent);
  if (!needsActivation(user) && user.accountStatus === 'PendingActivation') user.accountStatus = 'Active';
  await user.save();
  await syncProfileAccountStatus(user);
  await audit.log({ req, action: 'auth.legal_accepted', entityType: 'User', entityId: user._id, details: { termsVersion, privacyVersion, emailConsent: Boolean(emailConsent) } });
  return sessionUser(user);
}

function applyEmailConsent(user, enabled) {
  const now = new Date();
  if (enabled && !user.emailNotifications.enabled) {
    user.emailNotifications.enabled = true;
    user.emailNotifications.consentedAt = now;
  } else if (!enabled && user.emailNotifications.enabled) {
    user.emailNotifications.enabled = false;
    user.emailNotifications.withdrawnAt = now;
  }
}

// Keeps Donor/Recipient.accountStatus in step with the linked User.
async function syncProfileAccountStatus(user) {
  const { Donor, Recipient } = require('../models');
  if (user.donor) await Donor.updateOne({ _id: user.donor }, { $set: { accountStatus: user.accountStatus } });
  if (user.recipient) await Recipient.updateOne({ _id: user.recipient }, { $set: { accountStatus: user.accountStatus } });
}

module.exports = { login, refresh, logout, changePassword, acceptLegal, applyEmailConsent, sessionUser, syncProfileAccountStatus };
