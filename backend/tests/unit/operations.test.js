const { transitionError } = require('../../utils/transferRules');
const { applyScope, assertInScope } = require('../../utils/scope');
const v = require('../../validators/operationsValidators');

const ok = { screeningStatus: 'Cleared', hasUnit: true, remarks: 'r' };

describe('storage transfer rules', () => {
  test('cleared milk can move to awaiting pasteurization', () => {
    expect(transitionError('PendingScreening', 'AwaitingPasteurization', ok)).toBeNull();
  });
  test('uncleared milk cannot move to awaiting pasteurization', () => {
    expect(transitionError('PendingScreening', 'AwaitingPasteurization', { ...ok, screeningStatus: 'Pending' })).toMatch(/Cleared/);
    expect(transitionError('Quarantine', 'AwaitingPasteurization', { ...ok, screeningStatus: 'Failed' })).toMatch(/Cleared/);
  });
  test('quarantined milk cannot return to pending screening', () => {
    expect(transitionError('Quarantine', 'PendingScreening', ok)).toMatch(/Cannot move/);
  });
  test('disposal needs remarks but no unit', () => {
    expect(transitionError('Quarantine', 'Disposed', { ...ok, hasUnit: false, remarks: '' })).toMatch(/Remarks/);
    expect(transitionError('Quarantine', 'Disposed', { ...ok, hasUnit: false })).toBeNull();
  });
  test('non-disposal moves need a unit', () => {
    expect(transitionError('PendingScreening', 'Quarantine', { ...ok, hasUnit: false })).toMatch(/storage unit/);
  });
  test('disposed and later-phase statuses are not transferable here', () => {
    expect(transitionError('Disposed', 'Quarantine', ok)).toMatch(/cannot be transferred/);
  });
});

describe('outpost and facility scope', () => {
  const staff = { role: 'Staff', outposts: ['A'], facilities: [] };
  test('scoped staff get an $in filter', () => {
    expect(applyScope({}, staff, 'outpost', 'outpost')).toEqual({ outpost: { $in: ['A'] } });
  });
  test('out-of-scope filter value is replaced', () => {
    expect(applyScope({ outpost: 'B' }, staff, 'outpost', 'outpost')).toEqual({ outpost: { $in: ['A'] } });
  });
  test('unassigned staff and admins are not limited', () => {
    expect(applyScope({}, staff, 'facility', 'facility')).toEqual({});
    expect(applyScope({}, { role: 'Admin', outposts: ['A'] }, 'outpost', 'outpost')).toEqual({});
  });
  test('assertInScope rejects other outposts', () => {
    expect(() => assertInScope(staff, 'outpost', 'B')).toThrow();
    expect(() => assertInScope(staff, 'outpost', 'A')).not.toThrow();
  });
});

describe('operations validators', () => {
  const donorId = '507f1f77bcf86cd799439011';
  test('donation needs at least one bag with positive volume', () => {
    expect(v.createDonation.safeParse({ donorId, collectionDate: new Date(), bags: [] }).success).toBe(false);
    expect(v.createDonation.safeParse({ donorId, collectionDate: new Date(), bags: [{ volumeMl: 0 }] }).success).toBe(false);
    expect(v.createDonation.safeParse({ donorId, collectionDate: new Date(), bags: [{ volumeMl: '120' }] }).success).toBe(true);
  });
  test('schedules must be in the future', () => {
    expect(v.createSchedule.safeParse({ pickupAt: new Date(Date.now() - 86400000) }).success).toBe(false);
    expect(v.createSchedule.safeParse({ pickupAt: new Date(Date.now() + 86400000) }).success).toBe(true);
  });
  test('screening requires notes', () => {
    expect(v.screening.safeParse({ screeningStatus: 'Cleared', notes: '' }).success).toBe(false);
  });
});
