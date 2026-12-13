const { Notification, User } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate } = require('../utils/query');
const { holderFilter } = require('../utils/permissions');
const realtime = require('./realtime');
const push = require('./pushService');
const email = require('./emailService');

/**
 * Sends the optional channels (push, email) without delaying or failing the caller.
 * In-app storage is the source of truth; push and email are copies.
 */
function deliverExternally(userIds, { title, body, link, type }) {
  setImmediate(async () => {
    try {
      await push.sendToUsers(userIds, {
        title,
        body,
        data: { type, entityType: link && link.entityType, entityId: link && link.entityId },
      });
      const users = await User.find({ _id: { $in: userIds }, 'emailNotifications.enabled': true, email: { $nin: [null, ''] } }).select('email emailNotifications accountStatus');
      for (const u of users) await email.sendNotificationEmail(u, { title, body });
    } catch (err) {
      console.warn('External notification delivery failed:', err.message);
    }
  });
}

async function emitUnread(userId) {
  const unread = await Notification.countDocuments({ user: userId, readAt: null });
  realtime.emitToUser(String(userId), 'notification:count', { unread });
}

/**
 * Creates an in-app notification, pushes it over Socket.IO and sends the
 * optional push/email copies. dedupeKey makes retries safe: the same key for
 * the same user is stored and delivered once. Keep title/body free of medical details.
 */
async function notify(userId, { type, title, body = '', link = null, dedupeKey = null }) {
  if (!userId) return null;
  let notification;
  try {
    notification = await Notification.create({ user: userId, type, title, body, link: link || undefined, dedupeKey });
  } catch (err) {
    if (err && err.code === 11000) return null;
    console.error('Notification failed:', type, err.message);
    return null;
  }
  realtime.emitToUser(String(userId), 'notification:new', notification.toJSON());
  emitUnread(userId).catch(() => {});
  deliverExternally([userId], { title, body, link, type });
  return notification;
}

/**
 * Same notice to many users (e.g. an announcement audience). Duplicates by
 * dedupeKey are skipped, so the call can be repeated safely.
 */
async function notifyMany(userIds, { type, title, body = '', link = null, dedupeKey }) {
  const ids = [...new Set(userIds.map(String))];
  if (!ids.length) return { created: 0 };
  const docs = ids.map((user) => ({ user, type, title, body, link: link || undefined, dedupeKey }));
  let inserted = [];
  try {
    inserted = await Notification.insertMany(docs, { ordered: false });
  } catch (err) {
    // Duplicate keys are expected on repeats; keep the ones that were inserted.
    inserted = (err && err.insertedDocs) || [];
    const unexpected = ((err && err.writeErrors) || []).some((e) => (e.code || (e.err && e.err.code)) !== 11000);
    if (unexpected || !(err && err.writeErrors)) console.warn('notifyMany:', err && err.message);
  }
  for (const n of inserted) realtime.emitToUser(String(n.user), 'notification:new', n.toJSON ? n.toJSON() : n);
  if (inserted.length) deliverExternally(inserted.map((n) => n.user), { title, body, link, type });
  return { created: inserted.length };
}

/**
 * Active Staff and Admin accounts holding any of the permissions (new grants or
 * legacy names), plus every SuperAdmin, for staff alerts.
 */
async function staffWith(...permissions) {
  const users = await User.find({ accountStatus: 'Active', ...holderFilter(...permissions) }).select('_id');
  return users.map((u) => u._id);
}

async function listForUser(userId, { unreadOnly }, pagination) {
  const filter = { user: userId };
  if (unreadOnly) filter.readAt = null;
  const result = await paginate(Notification, filter, pagination);
  result.meta.unread = await Notification.countDocuments({ user: userId, readAt: null });
  return result;
}

async function markRead(userId, notificationId) {
  const n = await Notification.findOneAndUpdate(
    { _id: notificationId, user: userId },
    { $set: { readAt: new Date() } },
    { returnDocument: 'after' }
  );
  if (!n) throw ApiError.notFound('Notification not found');
  emitUnread(userId).catch(() => {});
  return n;
}

async function markAllRead(userId) {
  const res = await Notification.updateMany({ user: userId, readAt: null }, { $set: { readAt: new Date() } });
  emitUnread(userId).catch(() => {});
  return { updated: res.modifiedCount };
}

module.exports = { notify, notifyMany, staffWith, listForUser, markRead, markAllRead };
