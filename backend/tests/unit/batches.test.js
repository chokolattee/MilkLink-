const { nextStatus, batchPlanErrors, batchTotalMl, donorsOf } = require('../../utils/batchRules');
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

describe('batch plan (whole donations)', () => {
  const units = {
    a: { volumeMl: 1500, problem: null },
    b: { volumeMl: 1200, problem: null },
    x: { volumeMl: 100, problem: 'DO-1: donor screening is not confirmed yet (Stage A)' },
    big: { volumeMl: 5000, problem: null },
  };
  test('valid plan totals the chosen donations', () => {
    expect(batchPlanErrors(['a', 'b'], units)).toEqual({ errors: [], totalMl: 2700 });
  });
  test('a donation cannot be chosen twice', () => {
    expect(batchPlanErrors(['a', 'a'], units).errors.join()).toMatch(/twice/);
  });
  test('ineligible and unknown donations are rejected', () => {
    expect(batchPlanErrors(['x'], units).errors.join()).toMatch(/Stage A/);
    expect(batchPlanErrors(['zz'], units).errors.join()).toMatch(/not found/);
    expect(batchPlanErrors([], units).errors.join()).toMatch(/at least one/);
  });
  test('the batch limit applies only when the approved procedure sets one', () => {
    expect(batchPlanErrors(['big', 'a'], units).errors).toEqual([]);
    expect(batchPlanErrors(['big', 'a'], units, 6000).errors.join()).toMatch(/at most 6000 mL/);
  });
  test('batch total is the sum of the donations, never split or re-entered', () => {
    expect(batchTotalMl([{ totalVolumeMl: 1200 }, { totalVolumeMl: 350.5 }])).toBe(1550.5);
  });
  test('every mother in a pooled batch is kept, once each', () => {
    const d = [{ donor: 'm1' }, { donor: 'm2' }, { donor: { _id: 'm1' } }];
    expect(donorsOf(d)).toEqual(['m1', 'm2']);
  });
});

describe('stage rules', () => {
  const rules = require('../../utils/workflowRules');
  test('milk only moves forward one stage at a time', () => {
    expect(rules.stageMoveError('RawAwaitingDonorScreening', 'RawForPasteurization')).toBeNull();
    expect(rules.stageMoveError('RawForPasteurization', 'PasteurizedAwaitingCulture')).toBeNull();
    expect(rules.stageMoveError('PasteurizedAwaitingCulture', 'PasteurizedForDispensing')).toBeNull();
    expect(rules.stageMoveError('RawAwaitingDonorScreening', 'PasteurizedForDispensing')).toMatch(/cannot move/);
    expect(rules.stageMoveError('RawForPasteurization', 'PasteurizedForDispensing')).toMatch(/cannot move/);
    expect(rules.stageMoveError('PasteurizedForDispensing', 'RawForPasteurization')).toMatch(/cannot move/);
  });
  test('every batch status maps to one stage and one donation stage', () => {
    for (const s of ['Draft', 'PrePasteurizationTesting', 'Pasteurization']) expect(rules.BATCH_STAGE[s]).toBe('RawForPasteurization');
    for (const s of ['PostPasteurizationTesting', 'Cooling', 'PendingApproval']) expect(rules.BATCH_STAGE[s]).toBe('PasteurizedAwaitingCulture');
    expect(rules.BATCH_STAGE.Approved).toBe('PasteurizedForDispensing');
    expect(rules.BATCH_STAGE.Rejected).toBeNull();
    expect(rules.BATCH_DONATION_STAGE.Approved).toBe('Completed');
    expect(rules.BATCH_DONATION_STAGE.Rejected).toBe('Rejected');
  });
});

describe('batch validators', () => {
  test('approval accepts a shelf life in months or a future expiration date', () => {
    // Without either, the service uses the configured policy or refuses (batchExpiration).
    expect(v.approval.safeParse({ decision: 'Approved', shelfLifeMonths: 3 }).success).toBe(true);
    expect(v.approval.safeParse({ decision: 'Approved', shelfLifeMonths: 0 }).success).toBe(false);
    expect(v.approval.safeParse({ decision: 'Approved', expirationDate: new Date(Date.now() + 86400000) }).success).toBe(true);
    expect(v.approval.safeParse({ decision: 'Approved', expirationDate: new Date(Date.now() - 86400000) }).success).toBe(false);
  });
  test('rejection needs a reason', () => {
    expect(v.approval.safeParse({ decision: 'Rejected' }).success).toBe(false);
  });
  test('batches are created from selected whole donations, never bag plans or client totals', () => {
    expect(v.createBatch.safeParse({ donationIds: ['507f1f77bcf86cd799439011'] }).success).toBe(true);
    expect(v.createBatch.safeParse({ donationIds: [] }).success).toBe(false);
    const parsed = v.createBatch.parse({ donationIds: ['507f1f77bcf86cd799439011'], totalVolumeMl: 99999 });
    expect(parsed.totalVolumeMl).toBeUndefined();
  });
  test('lab step needs tests that agree with the result', () => {
    const pass = { name: 'Bacterial count', result: 'Passed' };
    const fail = { name: 'Bacterial count', result: 'Failed' };
    expect(v.labStep.safeParse({ result: 'Passed' }).success).toBe(false);
    expect(v.labStep.safeParse({ result: 'Passed', tests: [pass] }).success).toBe(true);
    expect(v.labStep.safeParse({ result: 'Passed', tests: [pass, fail] }).success).toBe(false);
    expect(v.labStep.safeParse({ result: 'Failed', tests: [pass] }).success).toBe(false);
    expect(v.labStep.safeParse({ result: 'Failed', tests: [fail] }).success).toBe(true);
  });
  test('completed pasteurization needs machine, readings and the pasteurized fridge', () => {
    const done = { status: 'Completed', machine: 'P-1', temperatureC: 62.5, holdMinutes: 30 };
    expect(v.pasteurizationStep.safeParse({ status: 'Completed' }).success).toBe(false);
    expect(v.pasteurizationStep.safeParse(done).success).toBe(false);
    expect(v.pasteurizationStep.safeParse({ ...done, storageUnitId: '507f1f77bcf86cd799439011' }).success).toBe(true);
    expect(v.pasteurizationStep.safeParse({ status: 'Failed' }).success).toBe(true);
  });
});
