const { z } = require('zod');
const mongoose = require('mongoose');
const { EMAIL_RE } = require('../models/common');

const trimmed = (max, min = 1) => z.string().trim().min(min, 'Required').max(max);

const phone = z
  .string()
  .trim()
  .transform((s) => s.replace(/[\s()-]/g, ''))
  .refine((s) => /^(\+63|0)\d{9,10}$/.test(s), 'Enter a valid Philippine contact number');

// Optional: '' and null mean "no email" (null); a missing key stays undefined
// so partial updates leave the stored email untouched.
const optionalEmail = z
  .union([z.literal(''), z.null(), z.string().trim().toLowerCase().max(254).regex(EMAIL_RE, 'Invalid email address')])
  .optional()
  .transform((v) => (v === undefined ? undefined : v || null));

const pastDate = z.coerce
  .date({ message: 'Invalid date' })
  .refine((d) => !Number.isNaN(d.getTime()) && d <= new Date(), 'Date cannot be in the future');

const objectId = z.string().refine((v) => mongoose.isValidObjectId(v), 'Invalid id');

const uuid = z.string().regex(/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i, 'Must be a UUID');

const pagination = {
  page: z.coerce.number().int().min(1).optional(),
  limit: z.coerce.number().int().min(1).max(100).optional(),
  // "field" or "-field". Each list service maps the field through its own allow-list.
  sort: z.string().regex(/^-?[A-Za-z][A-Za-z0-9.]{0,40}$/, 'Invalid sort').optional(),
};

const booleanish = z
  .union([z.boolean(), z.enum(['true', 'false'])])
  .transform((v) => v === true || v === 'true');

module.exports = { z, trimmed, phone, optionalEmail, pastDate, objectId, uuid, pagination, booleanish };
