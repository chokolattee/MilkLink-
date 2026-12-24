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
  const storageUnitId = '507f1f77bcf86cd799439012';
  test('donation needs the total volume, its unit and a fridge; bags are not accepted', () => {
    const ok = { donorId, collectionDate: new Date(), totalVolume: '1.2', volumeUnit: 'L', storageUnitId };
    expect(v.createDonation.safeParse(ok).success).toBe(true);
    expect(v.createDonation.safeParse({ ...ok, totalVolume: undefined }).success).toBe(false);
    expect(v.createDonation.safeParse({ ...ok, totalVolume: 0 }).success).toBe(false);
    expect(v.createDonation.safeParse({ ...ok, volumeUnit: 'oz' }).success).toBe(false);
    expect(v.createDonation.safeParse({ ...ok, volumeUnit: undefined }).success).toBe(false);
    expect(v.createDonation.safeParse({ ...ok, storageUnitId: undefined }).success).toBe(false);
    const parsed = v.createDonation.parse({ ...ok, bags: [{ volumeMl: 120 }] });
    expect(parsed).not.toHaveProperty('bags');
  });
  test('schedules must be in the future', () => {
    expect(v.createSchedule.safeParse({ pickupAt: new Date(Date.now() - 86400000) }).success).toBe(false);
    expect(v.createSchedule.safeParse({ pickupAt: new Date(Date.now() + 86400000) }).success).toBe(true);
  });
  test('old donation actions and statuses are gone', () => {
    expect(v.screening).toBeUndefined();
    expect(v.receive).toBeUndefined();
    expect(v.listDonations.safeParse({ collectionStatus: 'Received' }).data).not.toHaveProperty('collectionStatus');
    expect(v.listDonations.safeParse({ donationStage: 'Completed' }).success).toBe(true);
    expect(v.listInventory.safeParse({ stage: 'PasteurizedForDispensing' }).success).toBe(true);
    // Bag and bottle units are gone: the donation is the inventory unit.
    expect(v.listInventory.safeParse({ unitType: 'Bag' }).data).not.toHaveProperty('unitType');
    expect(v.listInventory.safeParse({ state: 'Reserved' }).success).toBe(false);
    expect(v.listInventory.safeParse({ assigned: 'false' }).success).toBe(true);
  });
  test('donors enter only an estimated total; per-bag estimates are dropped', () => {
    const parsed = v.createSchedule.parse({ pickupAt: new Date(Date.now() + 86400000), estimatedVolume: 1.2, estimatedVolumeUnit: 'L', estimatedBags: [{ volumeMl: 100 }] });
    expect(parsed.estimatedVolume).toBe(1.2);
    expect(parsed).not.toHaveProperty('estimatedBags');
  });
  test('volume correction needs the actual volume, unit and a reason', () => {
    expect(v.correctVolume.safeParse({ totalVolume: 500, volumeUnit: 'mL' }).success).toBe(false);
    expect(v.correctVolume.safeParse({ totalVolume: 500, volumeUnit: 'mL', reason: 'Re-measured' }).success).toBe(true);
  });
  test('discarding raw milk needs a reason', () => {
    expect(v.discard.safeParse({ reason: '' }).success).toBe(false);
    expect(v.discard.safeParse({ reason: 'Donor disqualified' }).success).toBe(true);
  });
});
