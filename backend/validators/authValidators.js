const { z, trimmed, phone, optionalEmail, pagination } = require('./common');
const { roles } = require('../config/contracts');
const { ALL_GRANTS } = require('../utils/permissions');

const login = z.object({
  username: trimmed(40),
  password: z.string().min(1).max(128),
});

const refresh = z.object({ refreshToken: z.string().min(20).max(200) });

const logout = z.object({
  refreshToken: z.string().max(200).optional(),
  allDevices: z.boolean().optional(),
});

const changePassword = z.object({
  currentPassword: z.string().min(1).max(128),
  newPassword: z.string().min(1).max(128),
});

const acceptLegal = z.object({
  termsAccepted: z.literal(true, { message: 'You must accept the Terms and Conditions' }),
  privacyAccepted: z.literal(true, { message: 'You must accept the Privacy Notice' }),
  termsVersion: trimmed(40),
  privacyVersion: trimmed(40),
  emailConsent: z.boolean().optional(),
});

const username = z.string().trim().toLowerCase().regex(/^[a-z0-9._-]{4,40}$/, '4-40 characters: letters, numbers, . _ -');

// Edit Profile: Philippine mobile number, 09 followed by 9 digits (11 in all).
// Spaces and dashes are ignored. Staff-entered numbers elsewhere keep `phone`.
const mobileNumber = z
  .string()
  .trim()
  .transform((s) => s.replace(/[\s-]/g, ''))
  .refine((s) => /^09\d{9}$/.test(s), 'Enter an 11-digit mobile number starting with 09');

// Same address rules as donor and recipient applications (Pasig barangay check).
const { profileAddress } = require('./applicationValidators');

const updateMe = z
  .object({
    username: username.optional(),
    email: optionalEmail,
    contactNumber: mobileNumber.optional(),
    address: profileAddress.optional(),
    emailNotifications: z.boolean().optional(),
  })
  .refine((v) => Object.values(v).some((x) => x !== undefined), 'Nothing to update');

// Module access ("donors") and actions ("donors:edit") from shared/contracts/permissions.json.
const grantList = z.array(z.enum(ALL_GRANTS)).max(ALL_GRANTS.length);

const createUser = z.object({
  fullName: trimmed(150),
  username: username.optional(),
  email: optionalEmail,
  contactNumber: phone,
  role: z.enum(['Staff', 'Admin']),
  permissions: grantList.default([]),
  facilities: z.array(trimmed(100)).max(20).default([]),
  outposts: z.array(trimmed(100)).max(20).default([]),
});

const updateUser = z.object({
  fullName: trimmed(150).optional(),
  email: optionalEmail,
  contactNumber: phone.optional(),
  role: z.enum(['Staff', 'Admin']).optional(),
  permissions: grantList.optional(),
  facilities: z.array(trimmed(100)).max(20).optional(),
  outposts: z.array(trimmed(100)).max(20).optional(),
});

/** Edit Permissions: the complete new set replaces the old one. */
const userPermissions = z.object({ permissions: grantList });

// Report Access Management (SuperAdmin): report keys and report actions.
const { REPORTS, REPORT_ACTION_KEYS, LEGACY_REPORT_ACTION_KEYS } = require('../utils/reportRules');
const userReportAccess = z.object({
  assignments: z.array(z.object({
    key: z.enum(REPORTS.map((r) => r.key)),
    actions: z.array(z.enum(REPORT_ACTION_KEYS)).max(REPORT_ACTION_KEYS.length),
  })).max(REPORTS.length).optional(),
  reports: z.array(z.enum(REPORTS.map((r) => r.key))).max(REPORTS.length).optional(),
  actions: z.array(z.enum(LEGACY_REPORT_ACTION_KEYS)).max(LEGACY_REPORT_ACTION_KEYS.length).optional(),
}).refine((v) => v.assignments !== undefined || (v.reports !== undefined && v.actions !== undefined), 'Provide report assignments');

const userStatus = z.object({ status: z.enum(['Active', 'Deactivated']) });

const listUsers = z.object({
  ...pagination,
  role: z.enum(roles.roles).optional(),
  accountStatus: z.enum(roles.accountStatuses).optional(),
  q: z.string().max(100).optional(),
  staffOnly: z.enum(['true', 'false']).optional(),
});

const setup = z.object({
  fullName: trimmed(150),
  username,
  password: z.string().min(1).max(128),
  email: optionalEmail,
  contactNumber: phone,
});

module.exports = { login, refresh, logout, changePassword, acceptLegal, updateMe, createUser, updateUser, userPermissions, userReportAccess, userStatus, listUsers, setup };
