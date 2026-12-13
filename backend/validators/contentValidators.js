const { z, objectId, pagination } = require('./common');
const { statuses } = require('../config/contracts');
const { CONTENT_AUDIENCES } = require('../utils/contentRules');

const AUDIENCES = CONTENT_AUDIENCES;
const status = z.enum(statuses.contentStatuses);
const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Use 24-hour HH:MM');

const audience = z
  .array(z.enum(AUDIENCES))
  .min(1, 'Choose at least one audience')
  .max(AUDIENCES.length)
  .transform((a) => [...new Set(a)]);
const category = z.string().trim().max(80).nullable().optional();
const tags = z
  .array(z.string().trim().min(1).max(40))
  .max(15, 'Use at most 15 tags')
  .transform((a) => {
    // Drop case-insensitive duplicates, keeping the first spelling.
    const seen = new Set();
    return a.filter((t) => {
      const k = t.toLowerCase();
      if (seen.has(k)) return false;
      seen.add(k);
      return true;
    });
  });

// Fields every content type shares.
const common = {
  title: z.string().trim().min(1).max(200),
  category,
  tags: tags.default([]),
  targetAudience: audience,
  publicationDate: z.coerce.date().nullable().optional(),
  status: status.default('Draft'),
};

const announcement = z.object({
  ...common,
  content: z.string().trim().min(1).max(20000),
});

const article = z.object({
  ...common,
  summary: z.string().trim().max(500).optional(),
  content: z.string().trim().min(1).max(50000),
});

const eventBase = z.object({
  ...common,
  description: z.string().trim().min(1).max(20000),
  date: z.coerce.date(),
  time: time.optional(),
  endTime: time.nullable().optional(),
  venue: z.string().trim().min(1).max(300),
  registrationDeadline: z.coerce.date().nullable().optional(),
  participantLimit: z.coerce.number().int().min(1).nullable().optional(),
  registrationStatus: z.enum(['Open', 'Closed']).default('Open'),
});
const deadlineOk = (v) => !v.registrationDeadline || !v.date || v.registrationDeadline <= v.date;
const deadlineMsg = { message: 'The registration deadline must be on or before the event date', path: ['registrationDeadline'] };
// HH:MM strings compare correctly as text.
const timesOk = (v) => !v.time || !v.endTime || v.endTime > v.time;
const timesMsg = { message: 'The end time must be after the start time', path: ['endTime'] };
const event = eventBase.refine(deadlineOk, deadlineMsg).refine(timesOk, timesMsg);

// Updates drop the create defaults (status 'Draft', registration 'Open'). Zod 4 applies
// defaults even inside .partial(), so an empty PATCH passed, and a PATCH that only
// changed the title silently reset a published item to Draft.
const withoutDefaults = (schema) =>
  z.object(Object.fromEntries(Object.entries(schema.shape).map(([k, f]) => [k, f instanceof z.ZodDefault ? f.unwrap() : f])));
const partial = (schema) => withoutDefaults(schema).partial().refine((v) => Object.keys(v).length > 0, 'Nothing to update');

const schemas = {
  announcements: { create: announcement, update: partial(announcement) },
  articles: { create: article, update: partial(article) },
  events: { create: event, update: partial(eventBase).refine(deadlineOk, deadlineMsg).refine(timesOk, timesMsg) },
};

const typeParam = z.object({ type: z.enum(['announcements', 'articles', 'events']) });
const typeIdParam = typeParam.extend({ id: objectId });
const typeImageParam = typeIdParam.extend({ fileId: objectId });
// Detail pages: the opaque content ref (22 base64url chars), or a legacy _id.
const typeRefParam = typeParam.extend({ id: z.union([z.string().regex(/^[A-Za-z0-9_-]{22}$/), objectId]) });
const listContent = z.object({
  ...pagination,
  q: z.string().max(100).optional(),
  status: status.optional(),
  category: z.string().max(80).optional(),
  tag: z.string().max(40).optional(),
  audience: z.enum(AUDIENCES).optional(),
  upcoming: z.enum(['true', 'false']).optional(),
  // Events only: 'past' lists events before today, newest first.
  when: z.enum(['upcoming', 'past']).optional(),
});
const attendance = z.object({ userId: objectId, attendance: z.enum(['Pending', 'Attended', 'Absent']) });

const taxonomyKind = z.object({ kind: z.enum(['category', 'tag']) });
const taxonomyList = z.object({ q: z.string().max(80).optional() });
const taxonomyCreate = z.object({
  kind: z.enum(['category', 'tag']),
  name: z.string().trim().min(1).max(80).regex(/^[\p{L}\p{N} &'\-/.]+$/u, 'Use letters, numbers, spaces and & \' - / . only'),
}).refine((v) => v.kind === 'category' || v.name.length <= 40, { message: 'Tags can be at most 40 characters', path: ['name'] });

module.exports = {
  AUDIENCES, schemas, typeParam, typeIdParam, typeRefParam, typeImageParam, listContent, attendance, taxonomyKind, taxonomyList, taxonomyCreate,
};
