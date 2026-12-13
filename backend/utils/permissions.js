const { legal, permissions: catalog } = require('../config/contracts');

const ADMIN_ROLES = ['Admin', 'SuperAdmin'];
const STAFF_ROLES = ['Staff', ...ADMIN_ROLES];
/** Roles whose access comes from assigned permissions. SuperAdmin is never restricted. */
const SCOPED_ROLES = ['Staff', 'Admin'];

// ---------- catalogue (shared/contracts/permissions.json) ----------

const MODULES = catalog.sections.flatMap((s) => s.modules);
const MODULE_BY_KEY = Object.fromEntries(MODULES.map((m) => [m.key, m]));
/** Every grant a Staff or Admin account can hold: module keys and "<module>:<action>". */
const ALL_GRANTS = MODULES.flatMap((m) => [m.key, ...m.actions.map((a) => `${m.key}:${a.key}`)]);
const GRANT_SET = new Set(ALL_GRANTS);
const LEGACY = Object.fromEntries(Object.entries(catalog.legacy).filter(([k]) => !k.startsWith('_')));
/** Modules every staff or admin account always has (own account settings). */
const LOCKED_MODULES = MODULES.filter((m) => m.locked).map((m) => m.key);
/** Modules only Admin accounts may hold (Staff can never be given them). */
const ADMIN_ONLY_MODULES = MODULES.filter((m) => m.adminOnly).map((m) => m.key);

function isAdmin(user) {
  return Boolean(user) && ADMIN_ROLES.includes(user.role);
}

/** Only SuperAdmin bypasses permission checks. */
function isSuperAdmin(user) {
  return Boolean(user) && user.role === 'SuperAdmin';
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

/** Current permission format. Accounts without it still carry the old module-level names. */
const PERMISSIONS_VERSION = 2;

/**
 * The grants an old-format permission list stands for, exactly as the
 * migration converts it: Admin accounts get everything (they bypassed every
 * check before), Staff get each old name's `migrate` list plus its modules.
 */
function migratedGrants(role, list) {
  if (role === 'Admin') return allGrants();
  const grants = new Set((list || []).filter((g) => GRANT_SET.has(g)));
  for (const p of list || []) {
    if (!LEGACY[p]) continue;
    for (const g of LEGACY[p].migrate) {
      grants.add(g);
      grants.add(g.split(':')[0]);
    }
  }
  return ALL_GRANTS.filter((g) => grants.has(g));
}

/**
 * The account's effective grants. Until scripts/migrate-permissions.js has run
 * (permissionsVersion not 2), old lists are read as their migrated equivalent,
 * so nobody is locked out between deploying the code and running the script.
 */
function grantList(user) {
  if (user.permissionsVersion === PERMISSIONS_VERSION) return user.permissions || [];
  return migratedGrants(user.role, user.permissions);
}

/**
 * True when a Staff or Admin account holds one grant. "<module>" checks module
 * access; "<module>:<action>" needs the module AND the action, so an action
 * never works without its module and module access never implies an action.
 */
function holds(user, grant) {
  if (isSuperAdmin(user)) return true;
  if (!user || !SCOPED_ROLES.includes(user.role)) return false;
  const [module, action] = String(grant).split(':');
  if (LOCKED_MODULES.includes(module)) return true;
  const list = grantList(user);
  if (!list.includes(module)) return false;
  return action ? list.includes(`${module}:${action}`) : true;
}

/**
 * True when the user holds ANY of the listed permissions. Each entry is a new
 * grant ("donors:edit", "donors") or an old module-level name
 * ("donors.manage"), which passes on any of its mapped runtime grants.
 */
function hasPermission(user, ...permissions) {
  if (!user) return false;
  if (isSuperAdmin(user)) return true;
  return permissions.some((p) => (LEGACY[p] ? LEGACY[p].runtime.some((g) => holds(user, g)) : holds(user, p)));
}

/** Expands permission names (new or legacy) into the grants they accept. */
function grantsFor(...permissions) {
  return [...new Set(permissions.flatMap((p) => (LEGACY[p] ? LEGACY[p].runtime : [p])))];
}

/**
 * MongoDB filter matching active-role users who hold any of the permissions,
 * for staff alerts and pickers. SuperAdmin always matches.
 */
function holderFilter(...permissions) {
  const notMigrated = { $ne: PERMISSIONS_VERSION };
  // Unmigrated Admin accounts still hold everything (see grantList).
  const or = [{ role: 'SuperAdmin' }, { role: 'Admin', permissionsVersion: notMigrated }];
  for (const g of grantsFor(...permissions)) {
    const [module, action] = g.split(':');
    const all = action ? [module, g] : [module];
    or.push({ role: { $in: SCOPED_ROLES }, permissionsVersion: PERMISSIONS_VERSION, permissions: { $all: all } });
    // Unmigrated Staff: old names whose migrated set contains this grant.
    const legacy = Object.keys(LEGACY).filter((l) => LEGACY[l].migrate.some((m) => m === g || m.split(':')[0] === g));
    if (legacy.length) or.push({ role: 'Staff', permissionsVersion: notMigrated, permissions: { $in: legacy } });
  }
  return { $or: or };
}

/** Removes unknown grants and duplicates; keeps catalogue order. */
function normalizeGrants(list) {
  const set = new Set((list || []).filter((g) => GRANT_SET.has(g)));
  return ALL_GRANTS.filter((g) => set.has(g));
}

/** Actions kept only where their module is also granted (for display and storage). */
function effectiveGrants(list) {
  const set = new Set(normalizeGrants(list));
  return [...set].filter((g) => !g.includes(':') || set.has(g.split(':')[0]));
}

/** Every grant, as given to existing Admin accounts by the migration. */
function allGrants() {
  return [...ALL_GRANTS];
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
  ADMIN_ROLES, STAFF_ROLES, SCOPED_ROLES, PROFILE_CHECKS,
  MODULES, MODULE_BY_KEY, ALL_GRANTS, LEGACY, LOCKED_MODULES, ADMIN_ONLY_MODULES,
  isAdmin, isSuperAdmin, isStaffAccount, isDonorAccount, isRecipientAccount,
  hasPermission, holds, grantsFor, holderFilter, normalizeGrants, effectiveGrants, allGrants, needsActivation,
  PERMISSIONS_VERSION, migratedGrants, grantList,
};
