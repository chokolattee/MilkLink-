// Phase 8: announcements, articles and events.
// Content managers (admins, and staff holding content.manage) create and edit
// content. Published items are visible only to their selected audience; the
// filter is applied here in the API, never only in the apps.
const { Announcement, Article, Event, File, ContentTaxonomy, Donor, Recipient } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom, escapeRegex } = require('../utils/query');
const audit = require('./auditService');
const fileService = require('./fileService');
const notifications = require('./notificationService');
const {
  audiencesFor, visibleFilter, registrationError, manageFilter, audienceError, canCreateTaxonomy,
  taxonomyKey, statusAction, sameSet, isStaffAccount,
} = require('../utils/contentRules');
const { hasPermission } = require('../utils/permissions');
const { newContentRef, CONTENT_REF } = require('../models/Content');

/**
 * Page URLs carry the item's opaque ref, not its _id. A 24-hex _id is still
 * accepted so links made before refs existed keep working; either way the
 * caller's visibility or management filter is applied, so an unknown,
 * hidden or forbidden item is the same 404.
 */
function idOrRef(value) {
  const v = String(value);
  if (CONTENT_REF.test(v)) return { ref: v };
  return { _id: v };
}

/** Gives items made before refs existed a ref (once), so clients never fall back to _id. */
async function ensureRefs(Model, items) {
  for (const item of items) {
    if (item.ref) continue;
    const ref = newContentRef();
    const r = await Model.updateOne({ _id: item._id, ref: { $exists: false } }, { $set: { ref } });
    if (r.modifiedCount) item.ref = ref;
    else item.ref = (await Model.findById(item._id).select('ref').lean())?.ref;
  }
  return items;
}

/** Status change -> the content action it needs. */
const STATUS_ACTIONS = { published: 'publish', unpublished: 'unpublish', archived: 'archive', restored: 'restore' };

/** Throws unless the user may move content from one status to another. */
function assertStatusAllowed(user, from, to) {
  const change = statusAction(from, to);
  if (change && !hasPermission(user, `content:${STATUS_ACTIONS[change]}`)) {
    throw ApiError.forbidden(`You do not have permission to ${STATUS_ACTIONS[change]} content`);
  }
}

// ---------- reader audience ----------

// Resolved once per request user object.
const groupCache = new WeakMap();

/** An active (not archived) profile linked to this user, from either side of the link. */
function linkedProfile(Model, ref, userId) {
  const or = [{ user: userId }];
  if (ref) or.push({ _id: ref });
  return Model.exists({ archivedAt: null, $or: or });
}

/**
 * Audience groups for a reader, from the database. Donors and Recipients are
 * User accounts: Donor/Recipient access depends only on a linked, active
 * Donor/Recipient profile (User.donor/User.recipient or Donor.user/Recipient.user),
 * never on the role name. Both links grant both groups.
 */
async function viewerGroups(user) {
  if (!user || isStaffAccount(user)) return audiencesFor(user);
  if (groupCache.has(user)) return groupCache.get(user);
  const [donor, recipient] = await Promise.all([
    linkedProfile(Donor, user.donor, user._id),
    linkedProfile(Recipient, user.recipient, user._id),
  ]);
  const groups = audiencesFor(user, { donor: Boolean(donor), recipient: Boolean(recipient) });
  groupCache.set(user, groups);
  return groups;
}

/** Published-content filter for this reader, with database-resolved audience groups. */
async function visibleFor(type, user, now = new Date()) {
  return visibleFilter(type, user, now, await viewerGroups(user));
}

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

const IMAGE_FIELDS = 'secureUrl mimeType sensitive format bytes originalFilename';
const COVER = { path: 'coverImage', select: IMAGE_FIELDS };
// Cover plus gallery, for detail views. Lists keep only the cover.
const MEDIA = [COVER, { path: 'images', select: IMAGE_FIELDS }];
// Most gallery images one item may hold.
const MAX_IMAGES = 20;
const PEOPLE = [
  { path: 'updatedBy', select: 'fullName' },
  { path: 'publishedBy', select: 'fullName' },
];

// Starting categories, offered only while none exist. Admins add, rename or
// retire categories afterwards; nothing in the apps depends on these names.
const DEFAULT_CATEGORIES = ['General', 'Breastfeeding', 'Milk Donation', 'Health and Nutrition', 'Events and Activities', 'Milk Bank Updates'];

function publicEvent(e, user) {
  const json = e.toJSON();
  const active = (e.participants || []).filter((p) => p.status === 'Registered');
  json.registeredCount = active.length;
  json.registered = Boolean(user && active.some((p) => String(p.user) === String(user._id)));
  delete json.participants;
  return json;
}

/** Strips management-only fields from what readers receive. */
function readerView(item, type, user) {
  const json = type === 'events' ? publicEvent(item, user) : item.toJSON();
  for (const k of ['updatedBy', 'publishedBy', 'archivedBy', 'archivedAt', 'notifiedAt']) delete json[k];
  return json;
}

/** Exact, case-insensitive match on a category or tag name. */
const exact = (v) => new RegExp(`^${escapeRegex(String(v).trim())}$`, 'i');

async function readerFilter(type, user, query) {
  const filter = await visibleFor(type, user);
  const today = new Date(new Date().setHours(0, 0, 0, 0));
  if (type === 'events' && query.when === 'past') filter.date = { $lt: today };
  else if (type === 'events' && query.upcoming !== 'false') filter.date = { $gte: today };
  if (query.category) filter.category = exact(query.category);
  if (query.tag) filter.tags = exact(query.tag);
  const rx = searchRegex(query.q);
  if (rx) filter.$and.push({ $or: [{ title: rx }, { tags: rx }, { category: rx }] });
  return filter;
}

async function listVisible(type, user, query, pagination) {
  const { Model } = typeOf(type);
  const filter = await readerFilter(type, user, query);
  const sort = type === 'events' ? { date: query.when === 'past' ? -1 : 1 } : { publicationDate: -1, createdAt: -1 };
  const { items, meta } = await paginate(Model, filter, pagination, {
    sort,
    // Gallery images too: the public page builds its photo gallery from them.
    populate: [...MEDIA, ...(type === 'articles' ? [{ path: 'author', select: 'fullName' }] : [])],
  });
  await ensureRefs(Model, items);
  return { items: items.map((i) => readerView(i, type, user)), meta };
}

async function getVisible(type, user, id) {
  const { Model } = typeOf(type);
  const item = await Model.findOne({ ...idOrRef(id), ...(await visibleFor(type, user)) })
    .populate(MEDIA)
    .populate(type === 'articles' ? { path: 'author', select: 'fullName' } : []);
  if (!item) throw ApiError.notFound('Not found');
  await ensureRefs(Model, [item]);
  return readerView(item, type, user);
}

/** Categories and tags used by content this viewer can see, for reader filters. */
async function facets(type, user) {
  const { Model } = typeOf(type);
  const filter = await visibleFor(type, user);
  if (type === 'events') filter.date = { $gte: new Date(new Date().setHours(0, 0, 0, 0)) };
  const [categories, tags] = await Promise.all([Model.distinct('category', filter), Model.distinct('tags', filter)]);
  const clean = (a) => [...new Set(a.filter(Boolean))].sort((x, y) => x.localeCompare(y));
  return { categories: clean(categories), tags: clean(tags) };
}

// ---------- taxonomy (categories and tags) ----------

async function ensureDefaultCategories() {
  if (await ContentTaxonomy.exists({ kind: 'category' })) return;
  await ContentTaxonomy.insertMany(
    DEFAULT_CATEGORIES.map((name) => ({ kind: 'category', name, key: taxonomyKey(name) })),
    { ordered: false }
  ).catch(() => {}); // a parallel request may have inserted them first
}

async function listTaxonomy(kind, query = {}) {
  if (kind === 'category') await ensureDefaultCategories();
  const filter = { kind, active: true };
  const rx = searchRegex(query.q);
  if (rx) filter.name = rx;
  return ContentTaxonomy.find(filter).sort({ name: 1 }).limit(200).select('kind name');
}

async function createTaxonomy(req, { kind, name }) {
  if (!canCreateTaxonomy(req.user, kind)) {
    throw ApiError.forbidden(kind === 'category' ? 'Only administrators can add categories' : 'You cannot add tags');
  }
  const clean = name.trim().replace(/\s+/g, ' ');
  const key = taxonomyKey(clean);
  const existing = await ContentTaxonomy.findOne({ kind, key });
  if (existing) {
    if (!existing.active) {
      existing.active = true;
      await existing.save();
    }
    return existing;
  }
  const item = await ContentTaxonomy.create({ kind, name: clean, key, createdBy: req.user._id });
  await audit.log({ req, action: `content.${kind}_created`, entityType: 'ContentTaxonomy', entityId: item._id, details: { name: clean } });
  return item;
}

/**
 * Checks category and tags against the configured lists and returns them in
 * their stored spelling. Values the item already had are kept even if they
 * were retired, so old content can still be edited.
 */
async function normalizeTaxonomy(input, current = {}) {
  if (input.category !== undefined) {
    if (input.category === null || input.category === '') input.category = null;
    else if (taxonomyKey(input.category) !== taxonomyKey(current.category)) {
      await ensureDefaultCategories();
      const found = await ContentTaxonomy.findOne({ kind: 'category', key: taxonomyKey(input.category), active: true });
      if (!found) throw ApiError.badRequest(`Unknown category: ${input.category}`, [{ field: 'category', message: 'Choose a category from the list' }]);
      input.category = found.name;
    }
  }
  if (input.tags !== undefined) {
    const keep = new Map((current.tags || []).map((t) => [taxonomyKey(t), t]));
    const wanted = input.tags.map((t) => taxonomyKey(t));
    const lookup = wanted.filter((k) => !keep.has(k));
    const found = lookup.length ? await ContentTaxonomy.find({ kind: 'tag', key: { $in: lookup }, active: true }) : [];
    const byKey = new Map(found.map((f) => [f.key, f.name]));
    const missing = lookup.filter((k) => !byKey.has(k));
    if (missing.length) {
      throw ApiError.badRequest(`Unknown tag(s): ${missing.join(', ')}`, [{ field: 'tags', message: 'Create the tag first, then select it' }]);
    }
    input.tags = wanted.map((k) => keep.get(k) || byKey.get(k));
  }
  return input;
}

// ---------- management ----------

/** The item, if this manager may see it; otherwise 404 (never reveal Admin-only items to staff). */
async function managedItem(type, user, id) {
  const { Model } = typeOf(type);
  const item = await Model.findOne({ _id: id, ...manageFilter(user) });
  if (!item) throw ApiError.notFound('Not found');
  return item;
}

async function adminList(type, user, query, pagination) {
  const { Model } = typeOf(type);
  const filter = { ...manageFilter(user) };
  if (query.status) filter.status = query.status;
  if (query.category) filter.category = exact(query.category);
  if (query.tag) filter.tags = exact(query.tag);
  // Staff keep their "no Admin audience" restriction when filtering by audience.
  if (query.audience) filter.targetAudience = filter.targetAudience ? { $all: [query.audience], $ne: 'Admin' } : query.audience;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ title: rx }, { tags: rx }, { category: rx }];
  const sort = sortFrom(
    query.sort,
    { title: 'title', status: 'status', createdAt: 'createdAt', updatedAt: 'updatedAt', publicationDate: 'publicationDate', date: 'date', category: 'category' },
    { updatedAt: -1 }
  );
  const page = await paginate(Model, filter, pagination, { sort, populate: [...MEDIA, ...PEOPLE], select: '-participants' });
  await ensureRefs(Model, page.items);
  return page;
}

async function adminGet(type, user, id) {
  const { Model } = typeOf(type);
  const item = await Model.findOne({ ...idOrRef(id), ...manageFilter(user) })
    .populate(MEDIA)
    .populate(PEOPLE)
    .populate(type === 'events' ? { path: 'participants.user', select: 'fullName role contactNumber' } : []);
  if (!item) throw ApiError.notFound('Not found');
  await ensureRefs(Model, [item]);
  return item;
}

/** Applies status side effects: publication/archive stamps. */
function stampStatus(item, user, from) {
  if (item.status === from) return;
  if (item.status === 'Published') {
    if (!item.publicationDate) item.publicationDate = new Date();
    item.publishedBy = user._id;
    item.archivedAt = null;
    item.archivedBy = null;
  } else if (item.status === 'Archived') {
    item.archivedAt = new Date();
    item.archivedBy = user._id;
  } else {
    item.archivedAt = null;
    item.archivedBy = null;
  }
}

async function create(req, type, input) {
  const { Model, entity } = typeOf(type);
  const err = audienceError(req.user, input.targetAudience);
  if (err) throw ApiError.forbidden(err);
  const doc = await normalizeTaxonomy({ ...input });
  if (type === 'articles') doc.author = req.user._id;
  else doc.createdBy = req.user._id;
  doc.updatedBy = req.user._id;
  const item = new Model(doc);
  assertStatusAllowed(req.user, 'Draft', item.status);
  stampStatus(item, req.user, 'Draft');
  await item.save();
  const name = entity.toLowerCase();
  await audit.log({
    req, action: `${name}.created`, entityType: entity, entityId: item._id,
    details: { status: item.status, targetAudience: item.targetAudience, category: item.category, tags: item.tags },
  });
  if (item.status !== 'Draft') {
    await audit.log({ req, action: `${name}.${statusAction('Draft', item.status)}`, entityType: entity, entityId: item._id });
  }
  return item;
}

async function update(req, type, id, input) {
  const { entity } = typeOf(type);
  const item = await managedItem(type, req.user, id);
  const before = {
    status: item.status,
    targetAudience: [...(item.targetAudience || [])],
    schedule: type === 'events' ? scheduleKey(item) : null,
  };

  if (input.targetAudience !== undefined) {
    const err = audienceError(req.user, input.targetAudience);
    if (err) throw ApiError.forbidden(err);
  }
  // Field edits need content:edit; a status change needs its own action
  // (publish, unpublish, archive, restore). Checked before anything is saved.
  if (Object.keys(input).some((k) => k !== 'status') && !hasPermission(req.user, 'content:edit')) {
    throw ApiError.forbidden('You do not have permission to edit content');
  }
  if (input.status !== undefined) assertStatusAllowed(req.user, before.status, input.status);
  await normalizeTaxonomy(input, item);
  Object.assign(item, input);

  // Older articles/events have no audience; publishing them requires one.
  if (item.status === 'Published' && !(item.targetAudience || []).length) {
    throw ApiError.badRequest('Choose at least one audience before publishing', [{ field: 'targetAudience', message: 'Required' }]);
  }
  if (type === 'events' && item.participantLimit != null) {
    const active = item.participants.filter((p) => p.status === 'Registered').length;
    if (item.participantLimit < active) throw ApiError.conflict(`${active} people are already registered`);
  }
  stampStatus(item, req.user, before.status);
  item.updatedBy = req.user._id;
  await item.save();

  const name = entity.toLowerCase();
  const fields = Object.keys(input).filter((k) => k !== 'status');
  if (fields.length) await audit.log({ req, action: `${name}.updated`, entityType: entity, entityId: item._id, details: { fields } });
  if (input.targetAudience !== undefined && !sameSet(before.targetAudience, item.targetAudience)) {
    await audit.log({
      req, action: `${name}.audience_changed`, entityType: entity, entityId: item._id,
      details: { from: before.targetAudience, to: item.targetAudience },
    });
  }
  const change = statusAction(before.status, item.status);
  if (change) {
    await audit.log({ req, action: `${name}.${change}`, entityType: entity, entityId: item._id, details: { from: before.status, to: item.status } });
  }
  if (type === 'events') await notifyEventChange(item, before);
  return item;
}

// Event fields whose change registered participants must hear about.
const EVENT_SCHEDULE_FIELDS = ['date', 'time', 'endTime', 'venue'];
const scheduleKey = (e) => EVENT_SCHEDULE_FIELDS.map((f) => (e[f] instanceof Date ? e[f].getTime() : e[f] ?? '')).join('|');

/** Tells registered participants when a published event moves or is withdrawn. */
async function notifyEventChange(item, before) {
  const users = (item.participants || []).filter((p) => p.status === 'Registered').map((p) => p.user);
  if (!users.length || before.status !== 'Published') return;
  const withdrawn = item.status !== 'Published';
  const moved = before.schedule !== scheduleKey(item);
  if (!withdrawn && !moved) return;
  await notifications.notifyMany(users, {
    type: 'event.updated',
    title: withdrawn ? 'Event withdrawn' : 'Event schedule changed',
    body: withdrawn
      ? `"${item.title}" is no longer scheduled.`.slice(0, 500)
      : `"${item.title}" has a new date, time or venue. Open MilkLink for the details.`.slice(0, 500),
    link: { entityType: 'Event', entityId: item._id },
    dedupeKey: `event:${item._id}:${withdrawn ? 'withdrawn' : `moved:${scheduleKey(item)}`}`,
  });
}

async function publish(req, type, id) {
  return update(req, type, id, { status: 'Published' });
}

/** Content is archived, never hard-deleted, so links in old notifications stay meaningful. */
async function archive(req, type, id) {
  return update(req, type, id, { status: 'Archived' });
}

/**
 * Deletes an item for good, with its cover, gallery images and attachments
 * (Cloudinary files included). Old notifications that link to it then open
 * "Not found". The audit log keeps the title and who deleted it.
 */
async function remove(req, type, id) {
  const { Model, entity } = typeOf(type);
  const item = await managedItem(type, req.user, id);
  const files = [item.coverImage, ...(item.images || []), ...(item.attachments || [])].filter(Boolean);
  await Model.deleteOne({ _id: item._id });
  await Promise.all(files.map((f) => removeFile(f, req.user)));
  await audit.log({
    req, action: `${entity.toLowerCase()}.deleted`, entityType: entity, entityId: item._id,
    details: { title: item.title, status: item.status, files: files.length },
  });
  return { _id: item._id, deleted: true };
}

async function setCover(req, type, id, file) {
  if (!file) throw ApiError.badRequest('Attach the image in the "file" field');
  const { Model, entity, cover } = typeOf(type);
  const item = await managedItem(type, req.user, id);
  // fileService checks the real type (magic bytes), JPG/PNG/WebP only, and the 5 MB limit.
  const doc = await fileService.createFile(file, cover, { uploadedBy: req.user._id, related: { model: entity, id: item._id } });
  const old = item.coverImage;
  item.coverImage = doc._id;
  item.updatedBy = req.user._id;
  try {
    await item.save();
  } catch (err) {
    await fileService.deleteFile(doc, req.user).catch(() => {});
    throw err;
  }
  if (old) await removeFile(old, req.user);
  await audit.log({
    req, action: `${entity.toLowerCase()}.cover_set`, entityType: entity, entityId: item._id,
    details: { fileId: String(doc._id), bytes: doc.bytes, format: doc.format },
  });
  return Model.findById(item._id).populate(MEDIA).populate(PEOPLE);
}

async function removeFile(fileId, actor) {
  const f = await File.findById(fileId);
  if (f && !f.deletedAt) await fileService.deleteFile(f, actor).catch(() => {});
}

async function removeCover(req, type, id) {
  const { Model, entity } = typeOf(type);
  const item = await managedItem(type, req.user, id);
  const old = item.coverImage;
  if (!old) return Model.findById(item._id).populate(MEDIA).populate(PEOPLE);
  item.coverImage = null;
  item.updatedBy = req.user._id;
  await item.save();
  await removeFile(old, req.user);
  await audit.log({ req, action: `${entity.toLowerCase()}.cover_removed`, entityType: entity, entityId: item._id });
  return Model.findById(item._id).populate(MEDIA).populate(PEOPLE);
}

/**
 * Adds gallery images. Each file is checked by fileService (real type by magic
 * bytes, JPG/PNG/WebP, 5 MB) and stored in Cloudinary as its own File record.
 * All or nothing: if one upload fails, the ones already stored are removed.
 */
async function addImages(req, type, id, files) {
  if (!files || !files.length) throw ApiError.badRequest('Attach the images in the "files" field');
  const { Model, entity, cover } = typeOf(type);
  const item = await managedItem(type, req.user, id);
  const current = (item.images || []).length;
  if (current + files.length > MAX_IMAGES) {
    throw ApiError.badRequest(`An item can hold at most ${MAX_IMAGES} images (it has ${current})`, [{ field: 'files', message: 'Too many images' }]);
  }
  const stored = [];
  try {
    for (const file of files) {
      stored.push(await fileService.createFile(file, cover, { uploadedBy: req.user._id, related: { model: entity, id: item._id } }));
    }
    // $push keeps images another manager added meanwhile.
    await Model.updateOne(
      { _id: item._id },
      { $push: { images: { $each: stored.map((d) => d._id) } }, $set: { updatedBy: req.user._id } }
    );
  } catch (err) {
    await Promise.all(stored.map((d) => fileService.deleteFile(d, req.user).catch(() => {})));
    throw err;
  }
  await audit.log({
    req, action: `${entity.toLowerCase()}.images_added`, entityType: entity, entityId: item._id,
    details: { fileIds: stored.map((d) => String(d._id)) },
  });
  return Model.findById(item._id).populate(MEDIA).populate(PEOPLE);
}

/** Removes one gallery image and deletes its file. Other images stay. */
async function removeImage(req, type, id, fileId) {
  const { Model, entity } = typeOf(type);
  const item = await managedItem(type, req.user, id);
  if (!(item.images || []).some((f) => String(f) === String(fileId))) throw ApiError.notFound('Image not found');
  await Model.updateOne({ _id: item._id }, { $pull: { images: fileId }, $set: { updatedBy: req.user._id } });
  await removeFile(fileId, req.user);
  await audit.log({ req, action: `${entity.toLowerCase()}.image_removed`, entityType: entity, entityId: item._id, details: { fileId: String(fileId) } });
  return Model.findById(item._id).populate(MEDIA).populate(PEOPLE);
}

// ---------- events ----------

async function register(req, id) {
  // Only events the user can actually see may be registered for.
  const event = await Event.findOne({ _id: id, ...(await visibleFor('events', req.user)) });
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
  await notifications.notify(req.user._id, {
    type: 'event.registered',
    title: 'Event registration confirmed',
    body: `You are registered for "${event.title}".`.slice(0, 500),
    link: { entityType: 'Event', entityId: event._id },
    // A new key per registration, so re-registering after a cancellation confirms again.
    dedupeKey: `event:${event._id}:registered:${req.user._id}:${Date.now()}`,
  });
  return getVisible('events', req.user, id);
}

async function unregister(req, id) {
  // Cancelling stays allowed after an audience change, so people can always withdraw.
  const res = await Event.updateOne(
    { _id: id, participants: { $elemMatch: { user: req.user._id, status: 'Registered' } } },
    { $set: { 'participants.$.status': 'Cancelled' } }
  );
  if (res.modifiedCount !== 1) throw ApiError.conflict('You are not registered for this event');
  await audit.log({ req, action: 'event.unregistered', entityType: 'Event', entityId: id });
  return getVisible('events', req.user, id).catch(() => ({ _id: id, registered: false }));
}

async function markAttendance(req, id, { userId, attendance }) {
  await managedItem('events', req.user, id);
  const res = await Event.updateOne(
    { _id: id, 'participants.user': userId },
    { $set: { 'participants.$.attendance': attendance, 'participants.$.attendanceMarkedBy': req.user._id } }
  );
  if (res.modifiedCount !== 1 && res.matchedCount !== 1) throw ApiError.notFound('Participant not found');
  await audit.log({ req, action: 'event.attendance', entityType: 'Event', entityId: id, details: { userId: String(userId), attendance } });
  return adminGet('events', req.user, id);
}

async function myEvents(user) {
  const events = await Event.find({
    ...(await visibleFor('events', user)),
    participants: { $elemMatch: { user: user._id, status: 'Registered' } },
  }).sort({ date: 1 }).populate(COVER).limit(50);
  return events.map((e) => readerView(e, 'events', user));
}

module.exports = {
  TYPES, DEFAULT_CATEGORIES, audiencesFor, visibleFilter, visibleFor, viewerGroups, registrationError,
  listVisible, getVisible, facets, listTaxonomy, createTaxonomy,
  adminList, adminGet, create, update, publish, archive, remove, setCover, removeCover, addImages, removeImage, MAX_IMAGES,
  register, unregister, markAttendance, myEvents,
};
