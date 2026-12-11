// Pure notification rules (no env or DB imports) so they can be unit-tested.

/** Whether a user should get email copies of notifications. Email consent is separate from Terms acceptance. */
function wantsEmail(user) {
  return Boolean(user && user.email && user.emailNotifications && user.emailNotifications.enabled && user.accountStatus === 'Active');
}

/** User filters for each announcement audience. Public has no account holders of its own. */
const AUDIENCE_QUERY = {
  All: { accountStatus: 'Active' },
  // Same rule as contentRules.audiencesFor: a non-staff account with a linked profile, not a role name.
  Donor: { accountStatus: 'Active', role: { $nin: ['Staff', 'Admin', 'SuperAdmin'] }, donor: { $ne: null } },
  Recipient: { accountStatus: 'Active', role: { $nin: ['Staff', 'Admin', 'SuperAdmin'] }, recipient: { $ne: null } },
  Staff: { accountStatus: 'Active', role: { $in: ['Staff', 'Admin', 'SuperAdmin'] } },
  Admin: { accountStatus: 'Active', role: { $in: ['Admin', 'SuperAdmin'] } },
};

function audienceQueries(targetAudience) {
  return (targetAudience || []).map((t) => AUDIENCE_QUERY[t]).filter(Boolean);
}

module.exports = { wantsEmail, AUDIENCE_QUERY, audienceQueries };
