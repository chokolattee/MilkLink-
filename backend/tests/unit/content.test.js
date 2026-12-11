const content = require('../../utils/contentRules');
const v = require('../../validators/contentValidators');

const day = 86400000;
const event = (over = {}) => ({
  status: 'Published',
  registrationStatus: 'Open',
  date: new Date(Date.now() + 7 * day),
  registrationDeadline: null,
  participantLimit: null,
  participants: [],
  ...over,
});

const audienceClause = (f) => f.$and[0].$or;

describe('content audiences', () => {
  test('public visitors only see public content', () => {
    expect(content.audiencesFor(null)).toEqual(['Public']);
    expect(audienceClause(content.visibleFilter('announcements', null))).toEqual([{ targetAudience: { $in: ['Public'] } }]);
  });
  test('a User linked to a Donor profile gets Donor access only', () => {
    for (const a of [content.audiencesFor({ role: 'User', donor: 'd1' }), content.audiencesFor({ role: 'User' }, { donor: true })]) {
      expect(a).toEqual(expect.arrayContaining(['Public', 'All', 'Donor']));
      expect(a).not.toContain('Recipient');
      expect(a).not.toContain('Staff');
      expect(a).not.toContain('Admin');
    }
  });
  test('a User linked to a Recipient profile gets Recipient access only', () => {
    const a = content.audiencesFor({ role: 'User' }, { recipient: true });
    expect(a).toContain('Recipient');
    expect(a).not.toContain('Donor');
    expect(a).not.toContain('Staff');
  });
  test('a User linked to both profiles gets both', () => {
    expect(content.audiencesFor({ role: 'User' }, { donor: true, recipient: true })).toEqual(['Public', 'All', 'Donor', 'Recipient']);
  });
  test('a User with no linked profile gets no Donor/Recipient access', () => {
    expect(content.audiencesFor({ role: 'User' })).toEqual(['Public', 'All']);
    expect(content.audiencesFor({ role: 'User', donor: 'd1' }, { donor: false })).toEqual(['Public', 'All']);
  });
  test('role names never grant Donor/Recipient access', () => {
    expect(content.audiencesFor({ role: 'Donor' })).toEqual(['Public', 'All']);
    expect(content.audiencesFor({ role: 'Recipient' })).toEqual(['Public', 'All']);
  });
  test('resolved groups are used in the filter', () => {
    const f = content.visibleFilter('announcements', { role: 'User' }, new Date(), ['Public', 'All', 'Donor']);
    expect(audienceClause(f)).toEqual([{ targetAudience: { $in: ['Public', 'All', 'Donor'] } }]);
  });
  test('staff see Staff but not Admin; admins see both', () => {
    expect(content.audiencesFor({ role: 'Staff' })).not.toContain('Admin');
    expect(content.audiencesFor({ role: 'Staff' })).toContain('Staff');
    expect(content.audiencesFor({ role: 'SuperAdmin' })).toEqual(expect.arrayContaining(['Staff', 'Admin']));
    expect(content.audiencesFor({ role: 'Admin' })).not.toContain('Donor');
  });
  test('"All" is for signed-in accounts, not public visitors', () => {
    expect(content.audiencesFor(null)).not.toContain('All');
  });
  test('only published content is visible', () => {
    expect(content.visibleFilter('articles', null).status).toBe('Published');
    expect(content.visibleFilter('events', null).status).toBe('Published');
  });
  test('articles and events are audience-targeted; legacy items without audience stay public only', () => {
    expect(audienceClause(content.visibleFilter('articles', null))).toEqual(
      expect.arrayContaining([{ targetAudience: { $in: ['Public'] } }, { targetAudience: { $size: 0 } }])
    );
    expect(audienceClause(content.visibleFilter('events', { role: 'Staff' }))).toHaveLength(3);
    expect(audienceClause(content.visibleFilter('announcements', null))).toHaveLength(1);
  });
});

describe('donor and recipient accounts', () => {
  const perms = require('../../utils/permissions');
  test('identified by linked profiles, never role names', () => {
    expect(perms.isDonorAccount({ role: 'User', donor: 'd1' })).toBe(true);
    expect(perms.isRecipientAccount({ role: 'User', recipient: 'r1' })).toBe(true);
    expect(perms.isDonorAccount({ role: 'User' })).toBe(false);
    expect(perms.isDonorAccount({ role: 'Donor' })).toBe(false);
    expect(perms.isRecipientAccount({ role: 'Recipient' })).toBe(false);
  });
  test('one account can hold both profiles', () => {
    const u = { role: 'User', donor: 'd1', recipient: 'r1' };
    expect(perms.isDonorAccount(u) && perms.isRecipientAccount(u)).toBe(true);
  });
  test('staff and admin accounts are never treated as profile owners', () => {
    expect(perms.isDonorAccount({ role: 'Staff', donor: 'd1' })).toBe(false);
    expect(perms.isRecipientAccount({ role: 'Admin', recipient: 'r1' })).toBe(false);
  });
  test('profile checks map donor/recipient kinds', () => {
    expect(perms.PROFILE_CHECKS.donor({ role: 'User', donor: 'd1' })).toBe(true);
    expect(perms.PROFILE_CHECKS.recipient({ role: 'User', donor: 'd1' })).toBe(false);
  });
});

describe('content management permissions', () => {
  test('admins and staff with content.manage can manage', () => {
    expect(content.canManage({ role: 'Admin' })).toBe(true);
    expect(content.canManage({ role: 'Staff', permissions: ['content.manage'] })).toBe(true);
    expect(content.canManage({ role: 'Staff', permissions: ['donors.manage'] })).toBe(false);
    expect(content.canManage({ role: 'Donor', permissions: ['content.manage'] })).toBe(false);
    expect(content.canManage(null)).toBe(false);
  });
  test('only admins target the Admin audience or add categories', () => {
    expect(content.audienceError({ role: 'Staff' }, ['Admin'])).toMatch(/administrators/);
    expect(content.audienceError({ role: 'Admin' }, ['Admin'])).toBeNull();
    expect(content.audienceError({ role: 'Admin' }, [])).toMatch(/at least one/);
    expect(content.canCreateTaxonomy({ role: 'Staff', permissions: ['content.manage'] }, 'category')).toBe(false);
    expect(content.canCreateTaxonomy({ role: 'Staff', permissions: ['content.manage'] }, 'tag')).toBe(true);
  });
  test('staff management lists exclude Admin-audience items', () => {
    expect(content.manageFilter({ role: 'Staff' })).toEqual({ targetAudience: { $ne: 'Admin' } });
    expect(content.manageFilter({ role: 'SuperAdmin' })).toEqual({});
  });
  test('status changes are named for the audit trail', () => {
    expect(content.statusAction('Draft', 'Published')).toBe('published');
    expect(content.statusAction('Published', 'Archived')).toBe('archived');
    expect(content.statusAction('Archived', 'Draft')).toBe('restored');
    expect(content.statusAction('Published', 'Published')).toBeNull();
  });
});

describe('event registration', () => {
  test('open future event accepts registration', () => {
    expect(content.registrationError(event(), 'u1')).toBeNull();
  });
  test('closed, past-deadline, past or full events refuse', () => {
    expect(content.registrationError(event({ registrationStatus: 'Closed' }), 'u1')).toMatch(/closed/);
    expect(content.registrationError(event({ registrationDeadline: new Date(Date.now() - day) }), 'u1')).toMatch(/deadline/);
    expect(content.registrationError(event({ date: new Date(Date.now() - 2 * day) }), 'u1')).toMatch(/already happened/);
    expect(content.registrationError(event({ participantLimit: 1, participants: [{ user: 'u2', status: 'Registered' }] }), 'u1')).toMatch(/full/);
  });
  test('cancelled places free up capacity; duplicates refused', () => {
    expect(content.registrationError(event({ participantLimit: 1, participants: [{ user: 'u2', status: 'Cancelled' }] }), 'u1')).toBeNull();
    expect(content.registrationError(event({ participants: [{ user: 'u1', status: 'Registered' }] }), 'u1')).toMatch(/already registered/);
  });
});

describe('content validators', () => {
  test('announcements need an audience', () => {
    expect(v.schemas.announcements.create.safeParse({ title: 'T', content: 'C', targetAudience: [] }).success).toBe(false);
  });
  test('event deadline cannot be after the event', () => {
    const date = new Date(Date.now() + 2 * day);
    expect(v.schemas.events.create.safeParse({ title: 'T', description: 'D', venue: 'V', date, targetAudience: ['Public'], registrationDeadline: new Date(date.getTime() + day) }).success).toBe(false);
  });
  test('every content type needs an audience; Admin audience is accepted by the schema', () => {
    expect(v.schemas.articles.create.safeParse({ title: 'T', content: 'C' }).success).toBe(false);
    expect(v.schemas.articles.create.safeParse({ title: 'T', content: 'C', targetAudience: ['Admin'] }).success).toBe(true);
    expect(v.schemas.announcements.create.safeParse({ title: 'T', content: 'C', targetAudience: ['Everyone'] }).success).toBe(false);
  });
  test('tags are de-duplicated and limited', () => {
    const r = v.schemas.announcements.create.parse({ title: 'T', content: 'C', targetAudience: ['Public'], tags: ['Milk', 'milk', 'Health'] });
    expect(r.tags).toEqual(['Milk', 'Health']);
    const many = Array.from({ length: 16 }, (_, i) => `t${i}`);
    expect(v.schemas.announcements.create.safeParse({ title: 'T', content: 'C', targetAudience: ['Public'], tags: many }).success).toBe(false);
  });
  test('event end time must follow the start time', () => {
    const date = new Date(Date.now() + 2 * day);
    const base = { title: 'T', description: 'D', venue: 'V', date, targetAudience: ['Public'] };
    expect(v.schemas.events.create.safeParse({ ...base, time: '10:00', endTime: '09:00' }).success).toBe(false);
    expect(v.schemas.events.create.safeParse({ ...base, time: '10:00', endTime: '12:00' }).success).toBe(true);
  });
  test('updates must change something', () => {
    expect(v.schemas.articles.update.safeParse({}).success).toBe(false);
    expect(v.schemas.articles.update.safeParse({ status: 'Published' }).success).toBe(true);
  });
  test('updates never fill in create defaults', () => {
    // Editing only the title must not reset a published item to Draft.
    expect(v.schemas.announcements.update.parse({ title: 'New title' })).toEqual({ title: 'New title' });
    expect(v.schemas.events.update.parse({ title: 'New title' })).toEqual({ title: 'New title' });
    expect(v.schemas.articles.create.parse({ title: 'T', content: 'C', targetAudience: ['Public'] }).status).toBe('Draft');
  });
});
