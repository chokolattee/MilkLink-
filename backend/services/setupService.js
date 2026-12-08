// One-time SuperAdmin bootstrap protected by SETUP_SECRET.
// A permanent lock document is written first, so setup can succeed only once,
// even under concurrent requests.
const crypto = require('crypto');
const { User, Counter } = require('../models');
const ApiError = require('../utils/ApiError');
const env = require('../config/env');
const { hashPassword, passwordProblems } = require('../utils/passwords');
const audit = require('./auditService');

const LOCK_ID = 'SETUP-SUPERADMIN-LOCK';

function secretMatches(given) {
  if (!env.setupSecret || typeof given !== 'string') return false;
  const a = crypto.createHash('sha256').update(given).digest();
  const b = crypto.createHash('sha256').update(env.setupSecret).digest();
  return crypto.timingSafeEqual(a, b);
}

async function isSetupRequired() {
  const [locked, superAdmin] = await Promise.all([Counter.exists({ _id: LOCK_ID }), User.exists({ role: 'SuperAdmin' })]);
  return !locked && !superAdmin;
}

async function createSuperAdmin(req, secret, input) {
  if (!(await isSetupRequired())) throw new ApiError(410, 'SETUP_COMPLETE', 'Initial setup has already been completed');
  if (!secretMatches(secret)) {
    await audit.log({ req, action: 'setup.rejected' });
    throw ApiError.forbidden('Invalid setup secret');
  }
  const problems = passwordProblems(input.password, { username: input.username });
  if (problems.length) throw ApiError.badRequest(`Password needs: ${problems.join(', ')}`);

  try {
    await Counter.create({ _id: LOCK_ID, seq: 1 });
  } catch (err) {
    if (err.code === 11000) throw new ApiError(410, 'SETUP_COMPLETE', 'Initial setup has already been completed');
    throw err;
  }

  const user = await User.create({
    fullName: input.fullName,
    username: input.username,
    passwordHash: await hashPassword(input.password),
    email: input.email || null,
    contactNumber: input.contactNumber,
    role: 'SuperAdmin',
    mustChangePassword: false,
  });
  await audit.log({ req, actor: user, action: 'setup.superadmin_created', entityType: 'User', entityId: user._id });
  return user;
}

module.exports = { isSetupRequired, createSuperAdmin };
