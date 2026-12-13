// Pure content rules (no DB imports) so they can be unit-tested.
const { hasPermission } = require('./permissions');

const CONTENT_AUDIENCES = ['Public', 'All', 'Donor', 'Recipient', 'Staff', 'Admin'];
const ADMIN_ROLES = ['Admin', 'SuperAdmin'];
const MANAGE_PERMISSION = 'content.manage';

const isAdminRole = (user) => Boolean(user) && ADMIN_ROLES.includes(user.role);

const isStaffAccount = (user) => Boolean(user) && (user.role === 'Staff' || isAdminRole(user));

/**
 * Audience groups a viewer belongs to. Null viewer = public visitor.
 *
 * Donors and Recipients are ordinary User accounts, so Donor/Recipient access
 * comes only from linked profiles, never from the role name. `links` says
 * which active profiles are linked ({ donor, recipient }); the service resolves
 * it from the database. Without `links`, the User's own profile references are
 * used. A User with both profiles gets both groups; with neither, only
 * Public + All. Staff/Admin access comes from the existing role configuration.
 * "All" means every signed-in account; public visitors only see "Public".
 */
function audiencesFor(user, links) {
  if (!user) return ['Public'];
  const groups = ['Public', 'All'];
  if (isAdminRole(user)) return [...groups, 'Staff', 'Admin'];
  if (user.role === 'Staff') return [...groups, 'Staff'];
  const l = links || { donor: Boolean(user.donor), recipient: Boolean(user.recipient) };
  if (l.donor) groups.push('Donor');
  if (l.recipient) groups.push('Recipient');
  return groups;
}

/**
 * Older articles and events were saved before they had an audience and were
 * always public once published. They keep that behaviour until edited.
 */
const LEGACY_PUBLIC = [{ targetAudience: { $exists: false } }, { targetAudience: { $size: 0 } }];

/**
 * Filter for published content a viewer may see. Every type is audience
 * targeted; only Published items whose publication date has arrived appear.
 */
function visibleFilter(type, user, now = new Date(), groups = audiencesFor(user)) {
  const audience = [{ targetAudience: { $in: groups } }];
  if (type !== 'announcements' && groups.includes('Public')) audience.push(...LEGACY_PUBLIC);
  const and = [{ $or: audience }];
  if (type !== 'events') and.push({ $or: [{ publicationDate: null }, { publicationDate: { $lte: now } }] });
  return { status: 'Published', $and: and };
}

/**
 * True when the user may open the content management screens and API
 * (Content Management module with view). SuperAdmin always may; Admin and
 * Staff need the assigned permission. Each operation checks its own action.
 */
function canManage(user) {
  return hasPermission(user, 'content:view');
}

/**
 * Extra filter applied to management lists. Staff with content permission do
 * not see or edit items targeted at the Admin audience.
 */
function manageFilter(user) {
  return isAdminRole(user) ? {} : { targetAudience: { $ne: 'Admin' } };
}

/** Why the user may not save this audience selection, or null. */
function audienceError(user, audience) {
  if (!Array.isArray(audience) || audience.length === 0) return 'Choose at least one audience';
  if (audience.includes('Admin') && !isAdminRole(user)) return 'Only administrators can target the Admin audience';
  return null;
}

/**
 * Categories: admin accounts with content:create. Tags: content:create or
 * content:edit (tags are added while writing or editing an item).
 */
function canCreateTaxonomy(user, kind) {
  return kind === 'category'
    ? isAdminRole(user) && hasPermission(user, 'content:create')
    : hasPermission(user, 'content:create', 'content:edit');
}

/** Lower-case, single-spaced key used to compare tag and category names. */
function taxonomyKey(name) {
  return String(name || '').trim().replace(/\s+/g, ' ').toLowerCase();
}

/** Status change described for the audit trail, or null when unchanged. */
function statusAction(from, to) {
  if (!to || from === to) return null;
  if (to === 'Published') return 'published';
  if (to === 'Archived') return 'archived';
  if (from === 'Archived') return 'restored';
  return 'unpublished';
}

const sameSet = (a = [], b = []) => a.length === b.length && [...a].sort().join('|') === [...b].sort().join('|');

/** Returns why a user cannot register for an event, or null. */
function registrationError(event, userId, now = new Date()) {
  if (event.status !== 'Published') return 'This event is not open';
  if (event.registrationStatus !== 'Open') return 'Registration is closed';
  if (event.registrationDeadline && new Date(event.registrationDeadline) < now) return 'The registration deadline has passed';
  if (new Date(event.date) < new Date(new Date(now).setHours(0, 0, 0, 0))) return 'This event has already happened';
  const active = (event.participants || []).filter((p) => p.status === 'Registered');
  if (active.some((p) => String(p.user) === String(userId))) return 'You are already registered';
  if (event.participantLimit != null && active.length >= event.participantLimit) return 'This event is full';
  return null;
}

module.exports = {
  CONTENT_AUDIENCES,
  MANAGE_PERMISSION,
  isStaffAccount,
  audiencesFor,
  visibleFilter,
  canManage,
  manageFilter,
  audienceError,
  canCreateTaxonomy,
  taxonomyKey,
  statusAction,
  sameSet,
  registrationError,
};
