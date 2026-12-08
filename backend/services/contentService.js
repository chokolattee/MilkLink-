// Phase 8: announcements, articles and events.
// Admins manage content. Published items are visible to their audience;
// public visitors see items meant for the public.
const { Announcement, Article, Event, File } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const audit = require('./auditService');
const fileService = require('./fileService');

const TYPES = {
  announcements: { Model: Announcement, entity: 'Announcement', cover: 'announcement-cover', dateField: 'publicationDate' },
  articles: { Model: Article, entity: 'Article', cover: 'article-image', dateField: 'publicationDate' },
  events: { Model: Event, entity: 'Event', cover: 'event-cover', dateField: 'date' },
};

function typeOf(type) {
  const t = TYPES[type];
  if (!t) throw ApiError.notFound('Unknown content type');
  return t;
}

const { audiencesFor, visibleFilter, registrationError } = require('../utils/contentRules');

const COVER = { path: 'coverImage', select: 'secureUrl mimeType sensitive' };

function publicEvent(e, user) {
  const json = e.toJSON();
  const active = (e.participants || []).filter((p) => p.status === 'Registered');
  json.registeredCount = active.length;
  json.registered = Boolean(user && active.some((p) => String(p.user) === String(user._id)));
  delete json.participants;
  return json;
}

async function listVisible(type, user, query, pagination) {
  const { Model } = typeOf(type);
  const filter = visibleFilter(type, user);
  if (type === 'events' && query.upcoming !== 'false') filter.date = { $gte: new Date(new Date().setHours(0, 0, 0, 0)) };
  if (type === 'articles' && query.category) filter.category = query.category;
  const rx = searchRegex(query.q);
  if (rx) filter.title = rx;
  const sort = type === 'events' ? { date: 1 } : { publicationDate: -1, createdAt: -1 };
  const { items, meta } = await paginate(Model, filter, pagination, { sort, populate: COVER });
  return { items: type === 'events' ? items.map((e) => publicEvent(e, user)) : items, meta };
}

async function getVisible(type, user, id) {
  const { Model } = typeOf(type);
  const item = await Model.findOne({ _id: id, ...visibleFilter(type, user) }).populate(COVER).populate(type === 'articles' ? { path: 'author', select: 'fullName' } : []);
  if (!item) throw ApiError.notFound('Not found');
  return type === 'events' ? publicEvent(item, user) : item;
}

// ---------- admin management ----------

async function adminList(type, query, pagination) {
  const { Model } = typeOf(type);
  const filter = {};
  if (query.status) filter.status = query.status;
  const rx = searchRegex(query.q);
  if (rx) filter.title = rx;
  const sort = sortFrom(
    query.sort,
    { title: 'title', status: 'status', createdAt: 'createdAt', publicationDate: 'publicationDate', date: 'date' },
    { createdAt: -1 }
  );
  return paginate(Model, filter, pagination, { sort, populate: COVER, select: '-participants' });
}

async function adminGet(type, id) {
  const { Model } = typeOf(type);
  const item = await Model.findById(id).populate(COVER).populate(type === 'events' ? { path: 'participants.user', select: 'fullName role contactNumber' } : []);
  if (!item) throw ApiError.notFound('Not found');
  return item;
}

async function create(req, type, input) {
  const { Model, entity } = typeOf(type);
  const doc = { ...input };
  if (type === 'articles') doc.author = req.user._id;
  else doc.createdBy = req.user._id;
  if (doc.status === 'Published' && type !== 'events' && !doc.publicationDate) doc.publicationDate = new Date();
  const item = await Model.create(doc);
  await audit.log({ req, action: `${entity.toLowerCase()}.created`, entityType: entity, entityId: item._id, details: { status: item.status } });
  return item;
}

async function update(req, type, id, input) {
  const { Model, entity } = typeOf(type);
  const item = await Model.findById(id);
  if (!item) throw ApiError.notFound('Not found');
  Object.assign(item, input);
  if (item.status === 'Published' && type !== 'events' && !item.publicationDate) item.publicationDate = new Date();
  if (type === 'events' && item.participantLimit != null) {
    const active = item.participants.filter((p) => p.status === 'Registered').length;
    if (item.participantLimit < active) throw ApiError.conflict(`${active} people are already registered`);
  }
  await item.save();
  await audit.log({ req, action: `${entity.toLowerCase()}.updated`, entityType: entity, entityId: item._id, details: { fields: Object.keys(input) } });
  return item;
}

/** Content is archived, never hard-deleted, so links in old notifications stay meaningful. */
async function archive(req, type, id) {
  return update(req, type, id, { status: 'Archived' });
}

async function setCover(req, type, id, file) {
  if (!file) throw ApiError.badRequest('Attach the image in the "file" field');
  const { Model, entity, cover } = typeOf(type);
  const item = await Model.findById(id);
  if (!item) throw ApiError.notFound('Not found');
  const doc = await fileService.createFile(file, cover, { uploadedBy: req.user._id, related: { model: entity, id: item._id } });
  const old = item.coverImage;
  item.coverImage = doc._id;
  await item.save();
  if (old) {
    const oldFile = await File.findById(old);
    if (oldFile && !oldFile.deletedAt) await fileService.deleteFile(oldFile, req.user._id).catch(() => {});
  }
  await audit.log({ req, action: `${entity.toLowerCase()}.cover_set`, entityType: entity, entityId: item._id });
  return Model.findById(item._id).populate(COVER);
}

// ---------- events ----------

async function register(req, id) {
  const event = await Event.findById(id);
  if (!event) throw ApiError.notFound('Not found');
  const err = registrationError(event, req.user._id);
  if (err) throw ApiError.conflict(err);
  const existing = event.participants.find((p) => String(p.user) === String(req.user._id));
  // Conditional update keeps the participant limit safe under concurrent sign-ups.
  const limitGuard = event.participantLimit == null
    ? {}
    : { $expr: { $lt: [{ $size: { $filter: { input: '$participants', cond: { $eq: ['$$this.status', 'Registered'] } } } }, event.participantLimit] } };
  const update = existing
    ? { $set: { 'participants.$[p].status': 'Registered', 'participants.$[p].registeredAt': new Date() } }
    : { $push: { participants: { user: req.user._id } } };
  const res = await Event.updateOne({ _id: id, ...limitGuard }, update, existing ? { arrayFilters: [{ 'p.user': req.user._id }] } : {});
  if (res.modifiedCount !== 1) throw ApiError.conflict('This event is full');
  await audit.log({ req, action: 'event.registered', entityType: 'Event', entityId: event._id });
  return getVisible('events', req.user, id);
}

async function unregister(req, id) {
  const res = await Event.updateOne(
    { _id: id, participants: { $elemMatch: { user: req.user._id, status: 'Registered' } } },
    { $set: { 'participants.$.status': 'Cancelled' } }
  );
  if (res.modifiedCount !== 1) throw ApiError.conflict('You are not registered for this event');
  await audit.log({ req, action: 'event.unregistered', entityType: 'Event', entityId: id });
  return getVisible('events', req.user, id);
}

async function markAttendance(req, id, { userId, attendance }) {
  const res = await Event.updateOne(
    { _id: id, 'participants.user': userId },
    { $set: { 'participants.$.attendance': attendance, 'participants.$.attendanceMarkedBy': req.user._id } }
  );
  if (res.modifiedCount !== 1 && res.matchedCount !== 1) throw ApiError.notFound('Participant not found');
  await audit.log({ req, action: 'event.attendance', entityType: 'Event', entityId: id, details: { userId: String(userId), attendance } });
  return adminGet('events', id);
}

async function myEvents(user) {
  const events = await Event.find({ participants: { $elemMatch: { user: user._id, status: 'Registered' } } }).sort({ date: 1 }).populate(COVER).limit(50);
  return events.map((e) => publicEvent(e, user));
}

module.exports = {
  TYPES, audiencesFor, visibleFilter, registrationError,
  listVisible, getVisible, adminList, adminGet, create, update, archive, setCover,
  register, unregister, markAttendance, myEvents,
};
