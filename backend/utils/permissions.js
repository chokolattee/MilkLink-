const { legal } = require('../config/contracts');

const ADMIN_ROLES = ['Admin', 'SuperAdmin'];

function isAdmin(user) {
  return Boolean(user) && ADMIN_ROLES.includes(user.role);
}

/** True when the user is an admin or a staff member holding any of the permissions. */
function hasPermission(user, ...permissions) {
  if (!user) return false;
  if (isAdmin(user)) return true;
  return user.role === 'Staff' && permissions.some((p) => (user.permissions || []).includes(p));
}

/** The user must change the temporary password or accept current legal documents. */
function needsActivation(user) {
  return Boolean(
    user.mustChangePassword ||
      !user.termsAcceptance ||
      user.termsAcceptance.version !== legal.termsVersion ||
      !user.privacyAcceptance ||
      user.privacyAcceptance.version !== legal.privacyVersion
  );
}

module.exports = { ADMIN_ROLES, isAdmin, hasPermission, needsActivation };
