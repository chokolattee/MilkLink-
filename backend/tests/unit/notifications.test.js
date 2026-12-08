const { wantsEmail, audienceQueries } = require('../../utils/notificationRules');

describe('email notifications', () => {
  const user = { email: 'a@b.co', emailNotifications: { enabled: true }, accountStatus: 'Active' };
  test('only opted-in active users with an email get copies', () => {
    expect(wantsEmail(user)).toBe(true);
    expect(wantsEmail({ ...user, emailNotifications: { enabled: false } })).toBe(false);
    expect(wantsEmail({ ...user, email: null })).toBe(false);
    expect(wantsEmail({ ...user, accountStatus: 'Deactivated' })).toBe(false);
    expect(wantsEmail(null)).toBe(false);
  });
});

describe('announcement audiences', () => {
  test('Public reaches no account holders on its own', () => {
    expect(audienceQueries(['Public'])).toEqual([]);
  });
  test('Staff includes admins; unknown audiences ignored', () => {
    const [q] = audienceQueries(['Staff', 'Nobody']);
    expect(q.role.$in).toEqual(['Staff', 'Admin', 'SuperAdmin']);
    expect(audienceQueries(['Staff', 'Nobody'])).toHaveLength(1);
  });
  test('only active accounts are notified', () => {
    for (const q of audienceQueries(['All', 'Donor', 'Recipient', 'Staff'])) expect(q.accountStatus).toBe('Active');
  });
});
