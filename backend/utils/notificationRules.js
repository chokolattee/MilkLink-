// Pure notification rules (no env or DB imports) so they can be unit-tested.

/** Whether a user should get email copies of notifications. Email consent is separate from Terms acceptance. */
function wantsEmail(user) {
  return Boolean(user && user.email && user.emailNotifications && user.emailNotifications.enabled && user.accountStatus === 'Active');
}

/** User filters for each announcement audience. Public has no account holders of its own. */
const AUDIENCE_QUERY = {
  All: { accountStatus: 'Active' },
  Donor: { accountStatus: 'Active', role: 'Donor' },
  Recipient: { accountStatus: 'Active', role: 'Recipient' },
  Staff: { accountStatus: 'Active', role: { $in: ['Staff', 'Admin', 'SuperAdmin'] } },
};

function audienceQueries(targetAudience) {
  return (targetAudience || []).map((t) => AUDIENCE_QUERY[t]).filter(Boolean);
}

module.exports = { wantsEmail, AUDIENCE_QUERY, audienceQueries };
