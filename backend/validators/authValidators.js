const { z, trimmed, phone, optionalEmail, pagination } = require('./common');
const { roles } = require('../config/contracts');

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

const createUser = z.object({
  fullName: trimmed(150),
  username: username.optional(),
  email: optionalEmail,
  contactNumber: phone,
  role: z.enum(['Staff', 'Admin']),
  permissions: z.array(z.enum(roles.staffPermissions)).max(20).default([]),
  facilities: z.array(trimmed(100)).max(20).default([]),
  outposts: z.array(trimmed(100)).max(20).default([]),
});

const updateUser = z.object({
  fullName: trimmed(150).optional(),
  email: optionalEmail,
  contactNumber: phone.optional(),
  role: z.enum(['Staff', 'Admin']).optional(),
  permissions: z.array(z.enum(roles.staffPermissions)).max(20).optional(),
  facilities: z.array(trimmed(100)).max(20).optional(),
  outposts: z.array(trimmed(100)).max(20).optional(),
});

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

module.exports = { login, refresh, logout, changePassword, acceptLegal, updateMe, createUser, updateUser, userStatus, listUsers, setup };
