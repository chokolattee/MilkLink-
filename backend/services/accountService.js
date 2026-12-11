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

const usernameTaken = async (username) => Boolean(await User.exists({ username }));
const tempExpiry = () => new Date(Date.now() + env.tempPasswordTtlHours * 60 * 60 * 1000);

// ---------- Own account ----------

async function getMe(userId) {
  const user = await User.findById(userId).populate('donor', 'donorCode eligibilityStatus verificationStatus').populate('recipient', 'recipientCode status');
  return sessionUser(user);
}

async function updateMe(req, { email, contactNumber, emailNotifications }) {
  const user = await User.findById(req.user._id);
  if (email !== undefined) user.email = email || null;
  if (contactNumber !== undefined) user.contactNumber = contactNumber;
  // Consent is stored independently of the address; email is sent only when both exist (Phase 9).
  if (emailNotifications !== undefined) applyEmailConsent(user, emailNotifications);
  await user.save();
  await audit.log({ req, action: 'account.updated', entityType: 'User', entityId: user._id, details: { fields: Object.keys(req.valid.body) } });
  return sessionUser(user);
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

async function createStaffUser(req, input) {
  const actor = req.user;
  if (input.role === 'Admin' && actor.role !== 'SuperAdmin') throw ApiError.forbidden('Only a SuperAdmin can create Admin accounts');
  const nameParts = input.fullName.trim().split(/\s+/);
  const username = input.username || (await generateUniqueUsername(nameParts[0], nameParts[nameParts.length - 1], usernameTaken));
  if (await usernameTaken(username)) throw ApiError.conflict('Username is already taken');

  const temporaryPassword = generateTempPassword();
  const user = await User.create({
    fullName: input.fullName,
    username,
    passwordHash: await hashPassword(temporaryPassword),
    email: input.email || null,
    contactNumber: input.contactNumber,
    role: input.role,
    permissions: input.role === 'Staff' ? input.permissions : [],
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
  if (changes.permissions !== undefined) target.permissions = target.role === 'Staff' ? changes.permissions : [];
  if (target.role !== 'Staff') target.permissions = [];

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
  updateMe,
  setProfileImage,
  createStaffUser,
  listUsers,
  getUser,
  updateUser,
  setUserStatus,
  resetPassword,
  issueProfileAccount,
};
