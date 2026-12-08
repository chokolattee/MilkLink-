// Restricts staff to their assigned outposts and facilities.
// Admins, and staff with no assignment, see everything.
const ApiError = require('./ApiError');
const { isAdmin } = require('./permissions');

function scoped(user, field) {
  const list = field === 'outpost' ? user.outposts : user.facilities;
  return !isAdmin(user) && user.role === 'Staff' && Array.isArray(list) && list.length > 0 ? list : null;
}

/** Adds an $in filter on `path` when the user is limited to certain outposts/facilities. */
function applyScope(filter, user, field, path) {
  const allowed = scoped(user, field);
  if (allowed) filter[path] = filter[path] && allowed.includes(filter[path]) ? filter[path] : { $in: allowed };
  return filter;
}

function assertInScope(user, field, value) {
  const allowed = scoped(user, field);
  if (allowed && !allowed.includes(value)) {
    throw ApiError.forbidden(`You are not assigned to ${field} "${value || 'unspecified'}"`);
  }
}

module.exports = { applyScope, assertInScope };
