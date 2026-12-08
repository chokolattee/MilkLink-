const { nextStatus, bottlePlanErrors, MAX_BOTTLES } = require('../../utils/batchRules');
const { transitionError } = require('../../utils/transferRules');
const v = require('../../validators/operationsValidators');

describe('batch stages', () => {
  test('happy path runs in order', () => {
    const path = [
      ['Draft', 'start', 'Started', 'PrePasteurizationTesting'],
      ['PrePasteurizationTesting', 'pre', 'Passed', 'Pasteurization'],
      ['Pasteurization', 'pasteurization', 'Completed', 'PostPasteurizationTesting'],
      ['PostPasteurizationTesting', 'post', 'Passed', 'Cooling'],
      ['Cooling', 'cooling', 'Completed', 'PendingApproval'],
      ['PendingApproval', 'approval', 'Approved', 'Approved'],
    ];
    for (const [from, step, outcome, to] of path) expect(nextStatus(from, step, outcome)).toEqual({ next: to });
  });
  test('any failure rejects the batch', () => {
    expect(nextStatus('PrePasteurizationTesting', 'pre', 'Failed').next).toBe('Rejected');
    expect(nextStatus('PostPasteurizationTesting', 'post', 'Failed').next).toBe('Rejected');
    expect(nextStatus('Cooling', 'cooling', 'Failed').next).toBe('Rejected');
  });
  test('steps cannot be skipped or repeated', () => {
    expect(nextStatus('Draft', 'pasteurization', 'Completed').error).toBeDefined();
    expect(nextStatus('Approved', 'approval', 'Approved').error).toBeDefined();
    expect(nextStatus('Rejected', 'start', 'Started').error).toBeDefined();
  });
});

describe('bottle plan', () => {
  const bags = {
    a: { volumeMl: 150, eligible: true },
    b: { volumeMl: 120, eligible: true },
    x: { volumeMl: 100, eligible: false, reason: 'not cleared' },
  };
  test('valid plan', () => {
    expect(bottlePlanErrors([{ volumeMl: 250, inventoryIds: ['a', 'b'] }], bags)).toEqual([]);
  });
  test('bottle over 250 mL or over its bags is rejected', () => {
    expect(bottlePlanErrors([{ volumeMl: 260, inventoryIds: ['a', 'b'] }], bags).join()).toMatch(/250/);
    expect(bottlePlanErrors([{ volumeMl: 200, inventoryIds: ['a'] }], bags).join()).toMatch(/more than its bags/);
  });
  test('a bag cannot go into two bottles', () => {
    expect(bottlePlanErrors([{ volumeMl: 100, inventoryIds: ['a'] }, { volumeMl: 50, inventoryIds: ['a'] }], bags).join()).toMatch(/more than once/);
  });
  test('ineligible and unknown bags are rejected', () => {
    expect(bottlePlanErrors([{ volumeMl: 50, inventoryIds: ['x'] }], bags).join()).toMatch(/not cleared/);
    expect(bottlePlanErrors([{ volumeMl: 50, inventoryIds: ['zz'] }], bags).join()).toMatch(/not found/);
  });
  test('capacity is limited to 46 bottles', () => {
    const many = Array.from({ length: MAX_BOTTLES + 1 }, () => ({ volumeMl: 1, inventoryIds: [] }));
    expect(bottlePlanErrors(many, bags).join()).toMatch(/at most 46/);
  });
});

describe('released inventory transfers', () => {
  const ok = { hasUnit: true, remarks: 'r' };
  test('released bottles can change freezer or be set aside', () => {
    expect(transitionError('Released', 'Released', ok)).toBeNull();
    expect(transitionError('Released', 'Quarantine', ok)).toBeNull();
  });
  test('expired bottles can only be disposed', () => {
    expect(transitionError('Expired', 'Released', ok)).toMatch(/Cannot move/);
    expect(transitionError('Expired', 'Disposed', ok)).toBeNull();
  });
});

describe('batch validators', () => {
  test('approval needs a future expiration date', () => {
    expect(v.approval.safeParse({ decision: 'Approved' }).success).toBe(false);
    expect(v.approval.safeParse({ decision: 'Approved', expirationDate: new Date(Date.now() + 86400000) }).success).toBe(true);
  });
  test('rejection needs a reason', () => {
    expect(v.approval.safeParse({ decision: 'Rejected' }).success).toBe(false);
  });
  test('completed cooling needs a storage unit', () => {
    expect(v.coolingStep.safeParse({ status: 'Completed' }).success).toBe(false);
    expect(v.coolingStep.safeParse({ status: 'Failed' }).success).toBe(true);
  });
});
