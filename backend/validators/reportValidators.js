const { z } = require('./common');
const { REPORTS } = require('../utils/reportRules');

const keyParam = z.object({ key: z.enum(REPORTS.map((r) => r.key)) });

const text = (max) => z.string().trim().min(1).max(max).optional();
const day = z
  .string()
  .trim()
  .refine((s) => !Number.isNaN(new Date(s).getTime()), 'Invalid date')
  .optional();

// Codes and usernames only; free-text search is not accepted.
const code = z
  .string()
  .trim()
  .regex(/^[A-Za-z0-9._-]{1,60}$/, 'Use the code exactly as shown')
  .optional();

const filters = {
  from: day,
  to: day,
  facility: text(100),
  outpost: text(100),
  donor: code,
  recipient: code,
  staff: code,
  batch: code,
  status: text(40),
};

const runQuery = z.object(filters);
const exportBody = z.object({ ...filters, format: z.enum(['csv', 'xlsx', 'pdf']) });
const printBody = runQuery;
const downloadQuery = z.object({ token: z.string().min(20).max(4096) });
// Saving keeps the report definition and the format it is downloaded in.
const saveBody = z.object({ ...filters, format: z.enum(['csv', 'xlsx', 'pdf']).optional() });
const savedIdParam = z.object({ id: z.string().regex(/^[a-f0-9]{24}$/i, 'Invalid id') });

module.exports = { keyParam, runQuery, exportBody, printBody, downloadQuery, saveBody, savedIdParam };
