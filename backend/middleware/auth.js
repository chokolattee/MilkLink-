const { User } = require('../models');
const ApiError = require('../utils/ApiError');
const asyncHandler = require('../utils/asyncHandler');
const { hasPermission, isStaffAccount, needsActivation, PROFILE_CHECKS } = require('../utils/permissions');
const tokens = require('../services/tokenService');

async function userFromRequest(req) {
  const header = req.get('authorization') || '';
  if (!header.startsWith('Bearer ')) return null;
  let payload;
  try {
    payload = tokens.verifyAccessToken(header.slice(7));
  } catch {
    throw ApiError.unauthenticated('Invalid or expired access token');
  }
  const user = await User.findById(payload.sub).select('+tokenVersion');
  if (!user || user.tokenVersion !== payload.tv) throw ApiError.unauthenticated('Session expired. Please log in again.');
  if (['Deactivated', 'Archived'].includes(user.accountStatus)) throw ApiError.forbidden('This account is not active');
  return user;
}

/**
 * Requires a valid access token. Unless allowPendingActivation is set, the
 * user must also have changed the temporary password and accepted the current
 * Terms and Privacy Notice.
 */
function authenticate({ allowPendingActivation = false } = {}) {
  return asyncHandler(async (req, res, next) => {
    const user = await userFromRequest(req);
    if (!user) throw ApiError.unauthenticated();
    if (!allowPendingActivation && needsActivation(user)) {
      throw new ApiError(403, 'ACTIVATION_REQUIRED', 'Accept the Terms and Privacy Notice and change your temporary password first');
    }
    req.user = user;
    next();
  });
}

/** Attaches req.user when a valid token is present; otherwise continues anonymously. */
const optionalAuth = asyncHandler(async (req, res, next) => {
  const user = await userFromRequest(req);
  if (user && !needsActivation(user)) req.user = user;
  next();
});

function requireRole(...roles) {
  return (req, res, next) => (req.user && roles.includes(req.user.role) ? next() : next(ApiError.forbidden()));
}

/**
 * SuperAdmin always passes. Staff and Admin need at least one of the listed
 * permissions: "<module>:<action>" (module access AND that action) or a module
 * key. Donor and recipient accounts never pass.
 */
function requirePermission(...permissions) {
  return (req, res, next) => (hasPermission(req.user, ...permissions) ? next() : next(ApiError.forbidden()));
}

/**
 * For routes shared by donors/recipients and staff: staff and admin accounts
 * need one of the permissions; other accounts pass to the service's own
 * ownership checks.
 */
function requireStaffPermission(...permissions) {
  return (req, res, next) => {
    if (!isStaffAccount(req.user)) return next();
    return hasPermission(req.user, ...permissions) ? next() : next(ApiError.forbidden());
  };
}

/**
 * The signed-in User must have a linked donor or recipient profile.
 * kind: 'donor' | 'recipient'. Role names are not used.
 */
function requireProfile(kind) {
  const check = PROFILE_CHECKS[kind];
  if (!check) throw new Error(`Unknown profile kind: ${kind}`);
  return (req, res, next) => (check(req.user) ? next() : next(ApiError.forbidden()));
}

module.exports = { authenticate, optionalAuth, requireRole, requirePermission, requireStaffPermission, requireProfile };
