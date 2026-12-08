const rules = require('../../utils/requestRules');
const v = require('../../validators/requestValidators');

const day = 86400000;
const current = { assessedQuantityMl: 1000, periodStart: new Date(Date.now() - day), periodEnd: new Date(Date.now() + day) };

describe('request actions', () => {
  test('approval only from Submitted or UnderReview', () => {
    expect(rules.actionError('approve', 'UnderReview')).toBeNull();
    expect(rules.actionError('approve', 'Completed')).toMatch(/Cannot/);
  });
  test('dispensing requires prepared milk', () => {
    expect(rules.actionError('dispense', 'ForPreparation')).toMatch(/Cannot/);
    expect(rules.actionError('dispense', 'ReadyForRelease')).toBeNull();
  });
  test('closed requests cannot be cancelled', () => {
    expect(rules.actionError('cancel', 'Completed')).toMatch(/Cannot/);
    expect(rules.actionError('cancel', 'ForPickupOrDelivery')).toMatch(/Cannot/);
  });
});

describe('assessment and validation', () => {
  test('expired or missing assessments are not current', () => {
    expect(rules.assessmentCurrent(current)).toBe(true);
    expect(rules.assessmentCurrent(null)).toBe(false);
    expect(rules.assessmentCurrent({ ...current, periodEnd: new Date(Date.now() - day) })).toBe(false);
  });
  test('missing assessment blocks; low stock and no prescription warn', () => {
    const request = { requestType: 'Outpatient', requestedQuantityMl: 500 };
    const blocked = rules.validateRequest({ request, assessment: null, availableMl: 1000, hasPrescription: true });
    expect(blocked.blocking.length).toBe(1);
    const warn = rules.validateRequest({ request, assessment: current, availableMl: 100, hasPrescription: false });
    expect(warn.blocking).toEqual([]);
    expect(warn.warnings.length).toBe(2);
  });
});

describe('approval decision', () => {
  const base = { approvedQuantityMl: 500, assessedQuantityMl: 1000, availableMl: 800, willingToWait: false };
  test('enough stock approves', () => {
    expect(rules.decideApproval(base)).toEqual({ status: 'Approved' });
  });
  test('insufficient stock waits only if willing', () => {
    expect(rules.decideApproval({ ...base, availableMl: 100, willingToWait: true })).toEqual({ status: 'WaitingForMilkAvailability' });
    expect(rules.decideApproval({ ...base, availableMl: 100 }).error).toMatch(/Only 100 mL/);
  });
  test('cannot approve more than assessed', () => {
    expect(rules.decideApproval({ ...base, approvedQuantityMl: 1200, availableMl: 5000 }).error).toMatch(/assessed/);
  });
});

describe('allocation', () => {
  test('cannot allocate over availability or approval', () => {
    const items = [{ code: 'B1', ok: true, quantityMl: 200, availableMl: 150 }];
    expect(rules.allocationErrors(items, 500).join()).toMatch(/only 150/);
    const over = [{ code: 'B1', ok: true, quantityMl: 200, availableMl: 200 }, { code: 'B2', ok: true, quantityMl: 200, availableMl: 200 }];
    expect(rules.allocationErrors(over, 300).join()).toMatch(/more than the approved/);
  });
  test('FEFO suggestion uses earliest expiry first', () => {
    const { plan, shortMl } = rules.suggestAllocation(
      [
        { id: 'late', availableMl: 200, expirationDate: '2027-03-01' },
        { id: 'early', availableMl: 150, expirationDate: '2027-01-01' },
      ],
      250
    );
    expect(plan).toEqual([{ inventoryId: 'early', quantityMl: 150 }, { inventoryId: 'late', quantityMl: 100 }]);
    expect(shortMl).toBe(0);
  });
  test('suggestion reports shortage', () => {
    expect(rules.suggestAllocation([{ id: 'a', availableMl: 100, expirationDate: '2027-01-01' }], 300).shortMl).toBe(200);
  });
});

describe('request validators', () => {
  test('inpatient requests need facility and ward', () => {
    expect(v.createRequest.safeParse({ requestType: 'Inpatient', requestedQuantityMl: 100 }).success).toBe(false);
    expect(v.createRequest.safeParse({ requestType: 'Inpatient', requestedQuantityMl: 100, facility: 'PCGH', ward: 'NICU' }).success).toBe(true);
  });
  test('delivery needs an address; rejection needs a reason', () => {
    expect(v.dispense.safeParse({ method: 'Delivery' }).success).toBe(false);
    expect(v.review.safeParse({ action: 'reject' }).success).toBe(false);
  });
});
