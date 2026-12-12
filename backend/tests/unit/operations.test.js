const { applyScope, assertInScope } = require('../../utils/scope');
const v = require('../../validators/operationsValidators');

describe('fridge registration', () => {
  const fridge = { name: 'Fridge 1', capacityMl: 20000, active: true };
  test('needs only a name and a positive capacity limit', () => {
    expect(v.createUnit.safeParse(fridge).success).toBe(true);
    expect(v.createUnit.safeParse({ name: 'Fridge 1', capacityMl: 500 }).data.active).toBe(true);
    expect(v.createUnit.safeParse({ ...fridge, capacityMl: 0 }).success).toBe(false);
    expect(v.createUnit.safeParse({ ...fridge, name: '' }).success).toBe(false);
  });
  test('old fields (code, facility, type, storage type) are ignored, not required', () => {
    const parsed = v.createUnit.parse({ ...fridge, code: 'X', facility: 'Y', type: 'Bad', storageType: 'Raw' });
    expect(parsed).toEqual(fridge);
    expect(v.updateUnit.parse({ name: 'A', type: 'Bad', storageType: 'Pasteurized', code: 'X' })).toEqual({ name: 'A' });
  });
  test('occupied and remaining capacity are never accepted from the client', () => {
    const parsed = v.updateUnit.parse({ occupiedMl: 5, remainingMl: 5, capacityMl: 100 });
    expect(parsed).not.toHaveProperty('occupiedMl');
    expect(parsed).not.toHaveProperty('remainingMl');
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
