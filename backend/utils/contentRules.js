// Pure content rules (no DB imports) so they can be unit-tested.

/** Audience groups a viewer belongs to. Null viewer = public visitor. */
function audiencesFor(user) {
  if (!user) return ['Public'];
  if (user.role === 'Donor') return ['All', 'Public', 'Donor'];
  if (user.role === 'Recipient') return ['All', 'Public', 'Recipient'];
  return ['All', 'Public', 'Donor', 'Recipient', 'Staff']; // staff and admins see everything published
}

/**
 * Filter for published content a viewer may see. Announcements are targeted;
 * articles and events are public once published.
 */
function visibleFilter(type, user, now = new Date()) {
  const filter = { status: 'Published' };
  if (type !== 'events') filter.$or = [{ publicationDate: null }, { publicationDate: { $lte: now } }];
  if (type === 'announcements') filter.targetAudience = { $in: audiencesFor(user) };
  return filter;
}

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

module.exports = { audiencesFor, visibleFilter, registrationError };
