// Account settings, staff/admin management, and issuing credentials to
// verified donors and recipients.
const { User, Donor, Recipient, File } = require('../models');
const ApiError = require('../utils/ApiError');
const env = require('../config/env');
const { hashPassword } = require('../utils/passwords');
const { generateTempPassword, generateUniqueUsername } = require('../utils/credentials');
const { withTransaction } = require('../utils/transaction');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const tokens = require('./tokenService');
const audit = require('./auditService');
const notifications = require('./notificationService');
const fileService = require('./fileService');
const { applyEmailConsent, sessionUser, syncProfileAccountStatus } = require('./authService');
const perms = require('../utils/permissions');
const { permissions: catalog } = require('../config/contracts');

const usernameTaken = async (username) => Boolean(await User.exists({ username }));
const tempExpiry = () => new Date(Date.now() + env.tempPasswordTtlHours * 60 * 60 * 1000);

// ---------- Own account ----------

async function getMe(userId) {
  const user = await User.findById(userId).populate('donor', 'donorCode eligibilityStatus verificationStatus').populate('recipient', 'recipientCode status');
  return sessionUser(user);
}

/** The residential address on the linked donor or recipient record, in one shape. */
function profileAddressOf(donor, recipient) {
  if (donor && donor.address) {
    const a = donor.address;
    return { outsidePasig: Boolean(a.outsidePasig), houseNumber: a.houseNumber || '', street: a.street || '', district: a.district || '', barangay: a.barangay || '', city: a.city || '', province: '' };
  }
  if (recipient && recipient.guardian) {
    const g = recipient.guardian;
    return { outsidePasig: !g.residesInPasig, houseNumber: g.houseNumber || '', street: g.street || '', district: g.district || '', barangay: g.barangay || '', city: g.city || '', province: g.province || '' };
  }
  return null;
}

/** Own profile for Edit Profile: the session user plus the residential address. */
async function getProfile(userId) {
  const user = await User.findById(userId);
  if (!user) throw ApiError.notFound('Account not found');
  const [donor, recipient] = await Promise.all([
    user.donor ? Donor.findById(user.donor).select('address archivedAt') : null,
    user.recipient ? Recipient.findById(user.recipient).select('guardian archivedAt') : null,
  ]);
  return {
    ...sessionUser(user),
    address: profileAddressOf(donor, recipient),
    // Staff and admin accounts have no residential address on record.
    addressEditable: Boolean((donor && !donor.archivedAt) || (recipient && !recipient.archivedAt)),
  };
}

/**
 * Edit Profile. Only the signed-in user's own account (req.user) is changed.
 * Username and email are checked for duplicates first; the unique index on
 * username is the final guard against a race. Email and mobile number are
 * mirrored to the linked donor or recipient record so staff see the same
 * details, and the address is stored there (User has no address field).
 */
async function updateMe(req, { username, email, contactNumber, address, emailNotifications }) {
  const userId = req.user._id;
  const current = await User.findById(userId);
  if (!current) throw ApiError.notFound('Account not found');

  // details use the validation-error shape so clients show the message under the field.
  const fieldError = (field, message) => [{ field, message }];
  const USERNAME_TAKEN = 'That username is already taken';
  if (username !== undefined && username !== current.username && (await User.exists({ username, _id: { $ne: userId } }))) {
    throw ApiError.conflict(USERNAME_TAKEN, fieldError('username', USERNAME_TAKEN));
  }
  const EMAIL_TAKEN = 'That email address is already used by another account';
  if (email && email !== current.email && (await User.exists({ email, _id: { $ne: userId } }))) {
    throw ApiError.conflict(EMAIL_TAKEN, fieldError('email', EMAIL_TAKEN));
  }
  if (address !== undefined && !current.donor && !current.recipient) {
    throw ApiError.badRequest('This account has no residential address on record', fieldError('address', 'No address on record'));
  }

  const changed = [];
  try {
    await withTransaction(async (session) => {
      const user = await User.findById(userId).session(session);
      if (username !== undefined && username !== user.username) {
        user.username = username;
        changed.push('username');
      }
      if (email !== undefined && (email || null) !== (user.email || null)) {
        user.email = email || null;
        changed.push('email');
      }
      if (contactNumber !== undefined && contactNumber !== user.contactNumber) {
        user.contactNumber = contactNumber;
        changed.push('contactNumber');
      }
      // Consent is stored independently of the address; email is sent only when both exist (Phase 9).
      if (emailNotifications !== undefined) applyEmailConsent(user, emailNotifications);
      await user.save({ session });

      const contact = {};
      if (changed.includes('email')) contact.email = user.email;
      if (changed.includes('contactNumber')) contact.contactNumber = user.contactNumber;

      if (user.donor) {
        const donor = await Donor.findById(user.donor).session(session);
        if (donor && !donor.archivedAt) {
          Object.assign(donor, contact);
          if (address !== undefined) {
            const { province, ...rest } = address;
            donor.address = { ...(donor.address ? donor.address.toObject() : {}), ...rest };
            changed.push('address');
          }
          await donor.save({ session });
        } else if (address !== undefined) {
          throw ApiError.conflict('Archived records cannot be edited');
        }
      }
      if (user.recipient) {
        const r = await Recipient.findById(user.recipient).session(session);
        if (r && !r.archivedAt) {
          Object.assign(r.guardian, contact);
          if (address !== undefined) {
            const { outsidePasig, ...rest } = address;
            Object.assign(r.guardian, rest, { residesInPasig: !outsidePasig });
            changed.push('address');
          }
          await r.save({ session });
        } else if (address !== undefined) {
          throw ApiError.conflict('Archived records cannot be edited');
        }
      }
      await audit.log({ req, action: 'account.updated', entityType: 'User', entityId: user._id, details: { fields: changed.length ? changed : Object.keys(req.valid.body) }, session });
    });
  } catch (err) {
    // Lost a race for the same username: report it like the check above.
    if (err && err.code === 11000 && err.keyPattern && err.keyPattern.username) {
      throw ApiError.conflict(USERNAME_TAKEN, fieldError('username', USERNAME_TAKEN));
    }
    throw err;
  }

  // Sign-in details changed: tell the owner in-app, in case it was not them.
  const signIn = changed.filter((f) => f === 'username' || f === 'email');
  if (signIn.length) {
    await notifications
      .notify(userId, {
        type: 'account.updated',
        title: 'Account details changed',
        body: `Your ${signIn.join(' and ')} ${signIn.length > 1 ? 'were' : 'was'} changed. If this was not you, contact the Human Milk Bank.`,
      })
      .catch((e) => console.error('Account change notice failed:', e.message));
  }
  return getProfile(userId);
}

/** Removes the profile picture. The old image is deleted after the account is updated. */
async function removeProfileImage(req) {
  const user = await User.findById(req.user._id);
  if (!user.profileImage) return getProfile(user._id);
  const previous = await File.findById(user.profileImage);
  user.profileImage = null;
  await user.save();
  if (previous) await fileService.deleteFile(previous, user).catch((e) => console.error('Old profile image cleanup failed:', e.message));
  await audit.log({ req, action: 'account.profile_image_removed', entityType: 'User', entityId: user._id });
  return getProfile(user._id);
}

async function setProfileImage(req, uploadedFile) {
  const user = await User.findById(req.user._id);
  const file = await fileService.createFile(uploadedFile, 'profile-image', {
    uploadedBy: user._id,
    related: { model: 'User', id: user._id },
  });
  const previous = user.profileImage ? await File.findById(user.profileImage) : null;
  user.profileImage = file._id;
  await user.save();
  if (previous) await fileService.deleteFile(previous, user).catch((e) => console.error('Old profile image cleanup failed:', e.message));
  return file;
}

// ---------- Staff and admin management ----------

function assertCanManage(actor, target) {
  if (String(actor._id) === String(target._id)) throw ApiError.forbidden('You cannot change your own account here');
  if (target.role === 'SuperAdmin') throw ApiError.forbidden('SuperAdmin accounts cannot be managed here');
  if (target.role === 'Admin' && actor.role !== 'SuperAdmin') throw ApiError.forbidden('Only a SuperAdmin can manage Admin accounts');
}

/**
 * Checks and cleans a permission set for a Staff or Admin account.
 * - Only Staff and Admin accounts hold permissions (SuperAdmin has full access; Users none).
 * - Staff never receive admin-only modules (User Management, System Settings).
 * - An Admin assigning permissions may only grant what they hold themselves,
 *   so nobody can hand out more access than they have.
 * - Actions without their module are dropped: they would never work.
 * Returns the cleaned list in catalogue order.
 */
function checkedGrants(actor, targetRole, requested) {
  if (!perms.SCOPED_ROLES.includes(targetRole)) throw ApiError.badRequest('Only Staff and Admin accounts have permissions');
  const grants = perms.effectiveGrants(requested);
  if (targetRole === 'Staff') {
    const adminOnly = grants.filter((g) => perms.ADMIN_ONLY_MODULES.includes(g.split(':')[0]));
    if (adminOnly.length) {
      throw ApiError.badRequest('Staff accounts cannot be given User Management or System Settings', [
        { field: 'permissions', message: `Remove: ${adminOnly.join(', ')}` },
      ]);
    }
  }
  if (!perms.isSuperAdmin(actor)) {
    const beyond = grants.filter((g) => !perms.holds(actor, g));
    if (beyond.length) {
      throw new ApiError(403, 'FORBIDDEN', 'You can only grant permissions you hold yourself', [
        { field: 'permissions', message: `Not yours to grant: ${beyond.join(', ')}` },
      ]);
    }
  }
  return grants;
}

const changedGrants = (before, after) => ({
  added: after.filter((g) => !before.includes(g)),
  removed: before.filter((g) => !after.includes(g)),
});

async function createStaffUser(req, input) {
  const actor = req.user;
  if (input.role === 'Admin' && actor.role !== 'SuperAdmin') throw ApiError.forbidden('Only a SuperAdmin can create Admin accounts');
  const nameParts = input.fullName.trim().split(/\s+/);
  const username = input.username || (await generateUniqueUsername(nameParts[0], nameParts[nameParts.length - 1], usernameTaken));
  if (await usernameTaken(username)) throw ApiError.conflict('Username is already taken');

  // New Staff and Admin accounts get only what is assigned here; assigning needs users:assign.
  const requested = input.permissions || [];
  if (requested.length && !perms.hasPermission(actor, 'users:assign')) {
    throw ApiError.forbidden('You do not have permission to assign permissions');
  }
  const permissions = checkedGrants(actor, input.role, requested);

  const temporaryPassword = generateTempPassword();
  const user = await User.create({
    fullName: input.fullName,
    username,
    passwordHash: await hashPassword(temporaryPassword),
    email: input.email || null,
    contactNumber: input.contactNumber,
    role: input.role,
    permissions,
    permissionsVersion: perms.PERMISSIONS_VERSION,
    facilities: input.facilities,
    outposts: input.outposts,
    mustChangePassword: true,
    tempPasswordExpiresAt: tempExpiry(),
    createdBy: actor._id,
  });
  await audit.log({ req, action: 'user.created', entityType: 'User', entityId: user._id, details: { role: user.role, permissions: user.permissions } });
  return { user, credentials: { username, temporaryPassword, expiresAt: user.tempPasswordExpiresAt } };
}

async function listUsers(query, pagination) {
  const filter = {};
  if (query.role) filter.role = query.role;
  if (query.accountStatus) filter.accountStatus = query.accountStatus;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ fullName: rx }, { username: rx }];
  // Staff Management lists only staff; "staff" covers Staff, Admin and SuperAdmin accounts.
  if (!query.role && query.staffOnly === 'true') filter.role = { $in: ['Staff', 'Admin', 'SuperAdmin'] };
  const sort = sortFrom(
    query.sort,
    { fullName: 'fullName', username: 'username', role: 'role', accountStatus: 'accountStatus', createdAt: 'createdAt', lastLoginAt: 'lastLoginAt' },
    { createdAt: -1 }
  );
  return paginate(User, filter, pagination, { sort });
}

async function getUser(id) {
  const user = await User.findById(id);
  if (!user) throw ApiError.notFound('User not found');
  return user;
}

async function updateUser(req, id, changes) {
  const target = await getUser(id);
  assertCanManage(req.user, target);
  // Convert an unmigrated account in place so the edit starts from its real access.
  if (perms.SCOPED_ROLES.includes(target.role)) {
    target.permissions = perms.grantList(target);
    target.permissionsVersion = perms.PERMISSIONS_VERSION;
  }
  const before = { role: target.role, permissions: [...target.permissions] };

  if (changes.role && changes.role !== target.role) {
    const staffRoles = ['Staff', 'Admin'];
    if (!staffRoles.includes(target.role) || !staffRoles.includes(changes.role)) {
      throw ApiError.badRequest('Only Staff and Admin roles can be switched');
    }
    if (changes.role === 'Admin' && req.user.role !== 'SuperAdmin') throw ApiError.forbidden('Only a SuperAdmin can grant Admin');
    target.role = changes.role;
  }
  for (const key of ['fullName', 'contactNumber', 'facilities', 'outposts']) {
    if (changes[key] !== undefined) target[key] = changes[key];
  }
  if (changes.email !== undefined) target.email = changes.email || null;
  if (changes.permissions !== undefined) {
    if (!perms.hasPermission(req.user, 'users:assign')) throw ApiError.forbidden('You do not have permission to assign permissions');
    target.permissions = checkedGrants(req.user, target.role, changes.permissions);
  } else if (target.role === 'Staff') {
    // Demoted to Staff: admin-only modules cannot stay.
    target.permissions = perms.effectiveGrants(target.permissions).filter((g) => !perms.ADMIN_ONLY_MODULES.includes(g.split(':')[0]));
  }

  const roleChanged = before.role !== target.role;
  await target.save();
  if (roleChanged) {
    // Old tokens carry the old role: invalidate them.
    await User.updateOne({ _id: target._id }, { $inc: { tokenVersion: 1 } });
    await tokens.revokeAllForUser(target._id);
  }

  await audit.log({
    req,
    action: roleChanged ? 'user.role_changed' : 'user.updated',
    entityType: 'User',
    entityId: target._id,
    details: { before, after: { role: target.role, permissions: target.permissions } },
  });
  return target;
}

/**
 * Edit Permissions: replaces a Staff or Admin account's module access and
 * actions. Same hierarchy as other account edits (never self, Admin accounts
 * only by a SuperAdmin, SuperAdmin never). The audit entry records who
 * changed it, the account, the previous and new sets and (via the log) when.
 */
async function setPermissions(req, id, requested) {
  const target = await getUser(id);
  assertCanManage(req.user, target);
  const before = perms.SCOPED_ROLES.includes(target.role) ? perms.grantList(target) : [];
  const after = checkedGrants(req.user, target.role, requested);
  target.permissions = after;
  target.permissionsVersion = perms.PERMISSIONS_VERSION;
  await target.save();
  await audit.log({
    req,
    action: 'user.permissions_changed',
    entityType: 'User',
    entityId: target._id,
    details: {
      account: { username: target.username, role: target.role },
      changedBy: { id: req.user._id, username: req.user.username, role: req.user.role },
      before,
      after,
      ...changedGrants(before, after),
    },
  });
  return target;
}

/** The permission catalogue for the editor, plus what this actor may grant. */
function permissionCatalog(actor) {
  return {
    sections: catalog.sections,
    adminOnlyModules: perms.ADMIN_ONLY_MODULES,
    lockedModules: perms.LOCKED_MODULES,
    assignable: perms.ALL_GRANTS.filter((g) => perms.holds(actor, g)),
  };
}

// ---------- Report Access Management (SuperAdmin only; routes enforce the role) ----------

const reportRules = require('../utils/reportRules');

/** One Staff or Admin account as the Report Access Management table shows it. */
function reportAccessRow(u) {
  return {
    _id: u._id,
    fullName: u.fullName,
    username: u.username,
    role: u.role,
    accountStatus: u.accountStatus,
    // false: no assignment yet; reports still follow module permissions.
    assigned: reportRules.hasAssignedAccess(u),
    reports: reportRules.assignedReportKeys(u),
    actions: reportRules.reportActionsOf(u),
    assignments: reportRules.assignedReportKeys(u).map((key) => ({
      key,
      actions: reportRules.reportActionsFor(u, key),
    })),
    hasReportsModule: perms.holds(u, 'reports') && perms.holds(u, 'reports:view'),
    updatedAt: u.reportAccess?.updatedAt || null,
  };
}

async function reportAccessList(query, pagination) {
  const filter = { role: { $in: perms.SCOPED_ROLES } };
  if (query.role && perms.SCOPED_ROLES.includes(query.role)) filter.role = query.role;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ fullName: rx }, { username: rx }];
  const sort = sortFrom(query.sort, { fullName: 'fullName', username: 'username', role: 'role' }, { fullName: 1 });
  const page = await paginate(User, filter, pagination, { sort });
  return { ...page, items: page.items.map(reportAccessRow) };
}

function reportAccessCatalog() {
  return {
    categories: reportRules.REPORT_CATEGORIES.map((c) => ({
      key: c.key,
      title: c.title,
      reports: c.reports.map((k) => ({ key: k, title: reportRules.REPORTS.find((r) => r.key === k).title })),
    })),
    actions: reportRules.REPORT_ACTIONS,
  };
}

/**
 * Replaces a Staff or Admin account's report assignment. SuperAdmin only,
 * never its own account (SuperAdmin accounts are not assignable). Audited
 * with the previous and new per-report actions.
 */
async function setReportAccess(req, id, { assignments, reports, actions }) {
  const target = await getUser(id);
  if (!perms.SCOPED_ROLES.includes(target.role)) throw ApiError.badRequest('Report access applies to Staff and Admin accounts only');
  if (String(target._id) === String(req.user._id)) throw ApiError.forbidden('You cannot change your own report access');
  const before = {
    assignments: reportRules.assignedReportKeys(target).map((key) => ({
      key,
      actions: reportRules.reportActionsFor(target, key),
    })),
  };
  const keys = new Set(reportRules.REPORTS.map((r) => r.key));
  const updatedAt = new Date();
  let after;
  if (assignments === undefined) {
    const nextReports = [...new Set(reports || [])].filter((key) => keys.has(key));
    const nextActions = reportRules.LEGACY_REPORT_ACTION_KEYS.filter((action) => (actions || []).includes(action));
    target.reportAccess = { reports: nextReports, actions: nextActions, updatedAt, updatedBy: req.user._id };
    after = { reports: nextReports, actions: nextActions };
  } else {
    const normalized = new Map();
    for (const assignment of assignments) {
      if (!keys.has(assignment.key)) continue;
      const granted = reportRules.REPORT_ACTION_KEYS.filter((action) => (assignment.actions || []).includes(action));
      if (granted.length) normalized.set(assignment.key, granted);
    }
    const nextAssignments = reportRules.REPORTS
      .filter((report) => normalized.has(report.key))
      .map((report) => ({ key: report.key, actions: normalized.get(report.key) }));
    const nextReports = nextAssignments.map((assignment) => assignment.key);
    const nextActions = reportRules.REPORT_ACTION_KEYS.filter((action) => nextAssignments.some((entry) => entry.actions.includes(action)));
    target.reportAccess = {
      reports: nextReports,
      actions: nextActions,
      assignments: nextAssignments,
      updatedAt,
      updatedBy: req.user._id,
    };
    after = { assignments: nextAssignments };
  }
  await target.save();
  await audit.log({
    req,
    action: 'user.report_access_changed',
    entityType: 'User',
    entityId: target._id,
    details: {
      account: { username: target.username, role: target.role },
      changedBy: { id: req.user._id, username: req.user.username, role: req.user.role },
      before,
      after,
    },
  });
  return reportAccessRow(target);
}

async function setUserStatus(req, id, status) {
  const target = await getUser(id);
  assertCanManage(req.user, target);
  target.accountStatus = status;
  await target.save();
  if (status !== 'Active') {
    await User.updateOne({ _id: target._id }, { $inc: { tokenVersion: 1 } });
    await tokens.revokeAllForUser(target._id);
  }
  await syncProfileAccountStatus(target);
  await audit.log({ req, action: 'user.status_changed', entityType: 'User', entityId: target._id, details: { status } });
  return target;
}

async function resetPassword(req, id) {
  const target = await getUser(id);
  assertCanManage(req.user, target);
  const temporaryPassword = generateTempPassword();
  await User.updateOne(
    { _id: target._id },
    {
      $set: { passwordHash: await hashPassword(temporaryPassword), mustChangePassword: true, tempPasswordExpiresAt: tempExpiry(), failedLoginCount: 0, lockUntil: null },
      $inc: { tokenVersion: 1 },
    }
  );
  await tokens.revokeAllForUser(target._id);
  await audit.log({ req, action: 'user.password_reset', entityType: 'User', entityId: target._id });
  return { username: target.username, temporaryPassword, expiresAt: tempExpiry() };
}

// ---------- Donor / recipient credential issuance ----------

/**
 * Creates the login for a verified donor or an approved recipient.
 * The temporary password is returned once and never stored in plain text.
 */
async function issueProfileAccount(req, kind, profileId) {
  const isDonor = kind === 'donor';
  const Model = isDonor ? Donor : Recipient;
  const profile = await Model.findById(profileId).populate(isDonor ? 'latestApplication' : 'application', 'status');
  if (!profile || profile.archivedAt) throw ApiError.notFound(`${isDonor ? 'Donor' : 'Recipient'} not found`);
  if (profile.user) throw ApiError.conflict('An account already exists for this profile');

  const application = isDonor ? profile.latestApplication : profile.application;
  if (isDonor ? profile.verificationStatus !== 'Verified' : !application || application.status !== 'Approved') {
    throw ApiError.conflict('The application must be reviewed and approved before an account is issued');
  }

  const first = isDonor ? profile.firstName : profile.guardian.firstName;
  const last = isDonor ? profile.lastName : profile.guardian.lastName;
  const fullName = isDonor ? profile.fullName : profile.guardianFullName;
  const contactNumber = isDonor ? profile.contactNumber : profile.guardian.contactNumber;
  const email = isDonor ? profile.email : profile.guardian.email;

  const username = await generateUniqueUsername(first, last, usernameTaken);
  const temporaryPassword = generateTempPassword();
  const passwordHash = await hashPassword(temporaryPassword);
  const expiresAt = tempExpiry();

  const user = await withTransaction(async (session) => {
    const [created] = await User.create(
      [
        {
          fullName,
          username,
          passwordHash,
          email: email || null,
          contactNumber,
          // Donors and recipients are ordinary User accounts; the linked profile below makes them one.
          role: 'User',
          mustChangePassword: true,
          tempPasswordExpiresAt: expiresAt,
          createdBy: req.user._id,
          [isDonor ? 'donor' : 'recipient']: profile._id,
        },
      ],
      { session }
    );
    // Conditional update guards against two staff issuing at the same time.
    const res = await Model.updateOne({ _id: profile._id, user: null }, { $set: { user: created._id, accountStatus: 'PendingActivation' } }, { session });
    if (res.modifiedCount !== 1) throw ApiError.conflict('An account already exists for this profile');
    await audit.log({ req, action: 'account.issued', entityType: isDonor ? 'Donor' : 'Recipient', entityId: profile._id, details: { userId: String(created._id), username }, session });
    return created;
  });

  await notifications.notify(user._id, {
    type: 'account.welcome',
    title: 'Welcome to MilkLink',
    body: 'Please accept the Terms and Privacy Notice and set your new password.',
    dedupeKey: 'account.welcome',
  });
  return { userId: user._id, username, temporaryPassword, expiresAt };
}

module.exports = {
  getMe,
  getProfile,
  updateMe,
  setProfileImage,
  removeProfileImage,
  createStaffUser,
  listUsers,
  getUser,
  updateUser,
  setPermissions,
  permissionCatalog,
  reportAccessList,
  reportAccessCatalog,
  setReportAccess,
  setUserStatus,
  resetPassword,
  issueProfileAccount,
};
