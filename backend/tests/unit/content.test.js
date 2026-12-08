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

describe('content audiences', () => {
  test('public visitors only see public announcements', () => {
    expect(content.audiencesFor(null)).toEqual(['Public']);
    expect(content.visibleFilter('announcements', null).targetAudience).toEqual({ $in: ['Public'] });
  });
  test('donors do not see recipient-only or staff announcements', () => {
    const a = content.audiencesFor({ role: 'Donor' });
    expect(a).toContain('Donor');
    expect(a).not.toContain('Recipient');
    expect(a).not.toContain('Staff');
  });
  test('only published content is visible', () => {
    expect(content.visibleFilter('articles', null).status).toBe('Published');
    expect(content.visibleFilter('events', null).status).toBe('Published');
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
    expect(v.schemas.events.create.safeParse({ title: 'T', description: 'D', venue: 'V', date, registrationDeadline: new Date(date.getTime() + day) }).success).toBe(false);
  });
  test('updates must change something', () => {
    expect(v.schemas.articles.update.safeParse({}).success).toBe(false);
    expect(v.schemas.articles.update.safeParse({ status: 'Published' }).success).toBe(true);
  });
  test('updates never fill in create defaults', () => {
    // Editing only the title must not reset a published item to Draft.
    expect(v.schemas.announcements.update.parse({ title: 'New title' })).toEqual({ title: 'New title' });
    expect(v.schemas.events.update.parse({ title: 'New title' })).toEqual({ title: 'New title' });
    expect(v.schemas.articles.create.parse({ title: 'T', content: 'C' }).status).toBe('Draft');
  });
});
