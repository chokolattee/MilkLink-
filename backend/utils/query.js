// Pagination, search and request-metadata helpers.

function parsePagination(query, { defaultLimit = 20, maxLimit = 100 } = {}) {
  const page = Math.max(1, Number.parseInt(query.page, 10) || 1);
  const limit = Math.min(maxLimit, Math.max(1, Number.parseInt(query.limit, 10) || defaultLimit));
  return { page, limit, skip: (page - 1) * limit };
}

function escapeRegex(text) {
  return String(text).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
}

/** Case-insensitive "contains" regex, capped in length to avoid expensive scans. */
function searchRegex(text) {
  if (typeof text !== 'string' || !text.trim()) return null;
  return new RegExp(escapeRegex(text.trim().slice(0, 100)), 'i');
}

function requestMeta(req) {
  return { ip: req.ip || null, userAgent: (req.get('user-agent') || '').slice(0, 300) || null };
}

async function paginate(model, filter, { page, limit, skip }, { sort = { createdAt: -1 }, populate, select } = {}) {
  let q = model.find(filter).sort(sort).skip(skip).limit(limit);
  if (populate) q = q.populate(populate);
  if (select) q = q.select(select);
  const [items, total] = await Promise.all([q, model.countDocuments(filter)]);
  return { items, meta: { page, limit, total, pages: Math.ceil(total / limit) } };
}

/**
 * Turns a `sort` query value ("field" or "-field") into a Mongo sort through an
 * allow-list of public names to database paths. Unknown fields use the fallback,
 * so clients can never sort on unindexed or private paths. A second key (_id)
 * keeps paging stable when values tie.
 */
function sortFrom(raw, allowed, fallback) {
  if (typeof raw === 'string' && raw) {
    const desc = raw.startsWith('-');
    const path = allowed[desc ? raw.slice(1) : raw];
    if (path) return { [path]: desc ? -1 : 1, _id: desc ? -1 : 1 };
  }
  return fallback;
}

module.exports = { parsePagination, escapeRegex, searchRegex, requestMeta, paginate, sortFrom };
