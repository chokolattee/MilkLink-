const { AuditLog } = require('../models');
const { requestMeta, paginate, searchRegex, sortFrom } = require('../utils/query');

/**
 * Records an audit entry. Inside a transaction (session given) a failure aborts
 * the operation; outside one, failures are logged but do not break the request.
 * Never put passwords, tokens or medical answers in details.
 */
async function log({ req, actor, action, entityType = null, entityId = null, details = {}, session } = {}) {
  const user = actor || (req && req.user) || null;
  const meta = req ? requestMeta(req) : {};
  const entry = {
    actor: user ? user._id : null,
    actorRole: user ? user.role : null,
    action,
    entityType,
    entityId,
    details,
    ip: meta.ip || null,
    userAgent: meta.userAgent || null,
  };
  if (session) {
    await AuditLog.create([entry], { session });
    return;
  }
  try {
    await AuditLog.create(entry);
  } catch (err) {
    console.error('Audit log write failed:', action, err.message);
  }
}

async function list(filters, pagination) {
  const q = {};
  if (filters.actor) q.actor = filters.actor;
  if (filters.action) q.action = filters.action;
  // Free-text search matches the action name (for example "request." finds every request event).
  const rx = searchRegex(filters.q);
  if (rx && !filters.action) q.action = rx;
  if (filters.entityType) q.entityType = filters.entityType;
  if (filters.entityId) q.entityId = filters.entityId;
  if (filters.from || filters.to) {
    q.createdAt = {};
    if (filters.from) q.createdAt.$gte = filters.from;
    if (filters.to) q.createdAt.$lte = filters.to;
  }
  const sort = sortFrom(filters.sort, { createdAt: 'createdAt', action: 'action', entityType: 'entityType' }, { createdAt: -1 });
  return paginate(AuditLog, q, pagination, { sort, populate: { path: 'actor', select: 'fullName username role' } });
}

module.exports = { log, list };
