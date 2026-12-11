const { legal } = require('../config/contracts');

const ADMIN_ROLES = ['Admin', 'SuperAdmin'];
const STAFF_ROLES = ['Staff', ...ADMIN_ROLES];

function isAdmin(user) {
  return Boolean(user) && ADMIN_ROLES.includes(user.role);
}

function isStaffAccount(user) {
  return Boolean(user) && STAFF_ROLES.includes(user.role);
}

/**
 * Donors and Recipients are ordinary User accounts. What makes an account a
 * donor or recipient is its linked profile (User.donor / User.recipient), never
 * the role name. One account may hold both links. Staff and admin accounts are
 * never treated as donor or recipient owners.
 */
function isDonorAccount(user) {
  return Boolean(user) && !isStaffAccount(user) && Boolean(user.donor);
}

function isRecipientAccount(user) {
  return Boolean(user) && !isStaffAccount(user) && Boolean(user.recipient);
}

/** 'donor' | 'recipient' -> the matching check. */
const PROFILE_CHECKS = { donor: isDonorAccount, recipient: isRecipientAccount };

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

module.exports = {
  ADMIN_ROLES, STAFF_ROLES, PROFILE_CHECKS,
  isAdmin, isStaffAccount, isDonorAccount, isRecipientAccount, hasPermission, needsActivation,
};
