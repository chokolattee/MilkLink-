const { z, objectId, pagination } = require('./common');
const { statuses } = require('../config/contracts');

const AUDIENCES = ['All', 'Donor', 'Recipient', 'Staff', 'Public'];
const status = z.enum(statuses.contentStatuses);
const time = z.string().regex(/^([01]\d|2[0-3]):[0-5]\d$/, 'Use 24-hour HH:MM');

const announcement = z.object({
  title: z.string().trim().min(1).max(200),
  content: z.string().trim().min(1).max(20000),
  targetAudience: z.array(z.enum(AUDIENCES)).min(1, 'Choose at least one audience'),
  publicationDate: z.coerce.date().nullable().optional(),
  status: status.default('Draft'),
});

const article = z.object({
  title: z.string().trim().min(1).max(200),
  content: z.string().trim().min(1).max(50000),
  category: z.string().trim().max(80).optional(),
  publicationDate: z.coerce.date().nullable().optional(),
  status: status.default('Draft'),
});

const eventBase = z.object({
  title: z.string().trim().min(1).max(200),
  description: z.string().trim().min(1).max(20000),
  date: z.coerce.date(),
  time: time.optional(),
  venue: z.string().trim().min(1).max(300),
  registrationDeadline: z.coerce.date().nullable().optional(),
  participantLimit: z.coerce.number().int().min(1).nullable().optional(),
  registrationStatus: z.enum(['Open', 'Closed']).default('Open'),
  status: status.default('Draft'),
});
const deadlineOk = (v) => !v.registrationDeadline || !v.date || v.registrationDeadline <= v.date;
const deadlineMsg = { message: 'The registration deadline must be on or before the event date', path: ['registrationDeadline'] };
const event = eventBase.refine(deadlineOk, deadlineMsg);

// Updates drop the create defaults (status 'Draft', registration 'Open'). Zod 4 applies
// defaults even inside .partial(), so an empty PATCH passed, and a PATCH that only
// changed the title silently reset a published item to Draft.
const withoutDefaults = (schema) =>
  z.object(Object.fromEntries(Object.entries(schema.shape).map(([k, f]) => [k, f instanceof z.ZodDefault ? f.unwrap() : f])));
const partial = (schema) => withoutDefaults(schema).partial().refine((v) => Object.keys(v).length > 0, 'Nothing to update');

const schemas = {
  announcements: { create: announcement, update: partial(announcement) },
  articles: { create: article, update: partial(article) },
  events: { create: event, update: partial(eventBase).refine(deadlineOk, deadlineMsg) },
};

const typeParam = z.object({ type: z.enum(['announcements', 'articles', 'events']) });
const typeIdParam = typeParam.extend({ id: objectId });
const listContent = z.object({
  ...pagination,
  q: z.string().max(100).optional(),
  status: status.optional(),
  category: z.string().max(80).optional(),
  upcoming: z.enum(['true', 'false']).optional(),
});
const attendance = z.object({ userId: objectId, attendance: z.enum(['Pending', 'Attended', 'Absent']) });

module.exports = { schemas, typeParam, typeIdParam, listContent, attendance };
