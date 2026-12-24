const rules = require('../../utils/requestRules');
const v = require('../../validators/requestValidators');

const day = 86400000;
const current = { assessedQuantityMl: 1000, periodStart: new Date(Date.now() - day), periodEnd: new Date(Date.now() + day) };

describe('milk requirement assessment at application approval', () => {
  const appV = require('../../validators/applicationValidators');
  test('totals: per day, per feeding, liters and other', () => {
    expect(rules.assessmentTotals({ volume: 300, volumeUnit: 'mL', frequency: 'PerDay', durationDays: 7 })).toEqual({ volumeMl: 300, dailyVolumeMl: 300, totalMl: 2100 });
    expect(rules.assessmentTotals({ volume: 30, volumeUnit: 'mL', frequency: 'PerFeeding', feedingsPerDay: 8, durationDays: 10 }).totalMl).toBe(2400);
    expect(rules.assessmentTotals({ volume: 0.5, volumeUnit: 'L', frequency: 'PerDay', durationDays: 2 }).totalMl).toBe(1000);
    expect(rules.assessmentTotals({ volume: 1, volumeUnit: 'L', frequency: 'Other', dailyVolumeMl: 250, durationDays: 4 }).totalMl).toBe(1000);
    expect(rules.assessmentTotals({ volume: 30, volumeUnit: 'mL', frequency: 'PerFeeding', durationDays: 4 }).totalMl).toBeNull();
  });
  test('validator needs the details each frequency depends on', () => {
    const ok = { volume: 300, volumeUnit: 'mL', frequency: 'PerDay', durationDays: 7 };
    expect(appV.milkAssessment.safeParse(ok).success).toBe(true);
    expect(appV.milkAssessment.safeParse({ ...ok, frequency: 'PerFeeding' }).success).toBe(false);
    expect(appV.milkAssessment.safeParse({ ...ok, frequency: 'Other' }).success).toBe(false);
    expect(appV.milkAssessment.safeParse({ ...ok, frequency: 'Other', frequencyOther: 'Every 3 hours', dailyVolumeMl: 240 }).success).toBe(true);
    expect(appV.milkAssessment.safeParse({ ...ok, volume: 6, volumeUnit: 'L' }).success).toBe(false); // over 5000 mL a day
    expect(appV.milkAssessment.safeParse({ ...ok, durationDays: 0 }).success).toBe(false);
  });
  test('review accepts approval with an assessment', () => {
    expect(appV.review.safeParse({ status: 'Approved', milkAssessment: { volume: 300, volumeUnit: 'mL', frequency: 'PerDay', durationDays: 7 } }).success).toBe(true);
  });
});

describe('request statuses (TCHMB flow)', () => {
  test('only Pending requests can be reserved', () => {
    expect(rules.actionError('reserve', 'Pending')).toBeNull();
    expect(rules.actionError('reserve', 'Reserved')).toMatch(/Cannot/);
  });
  test('dispensing and hand-over need a Reserved request', () => {
    expect(rules.actionError('dispense', 'Pending')).toMatch(/Cannot/);
    expect(rules.actionError('dispense', 'Reserved')).toBeNull();
    expect(rules.actionError('handover', 'Reserved')).toBeNull();
    expect(rules.actionError('handover', 'Done')).toMatch(/Cannot/);
  });
  test('Done and Canceled requests cannot be canceled', () => {
    expect(rules.actionError('cancel', 'Pending')).toBeNull();
    expect(rules.actionError('cancel', 'Reserved')).toBeNull();
    expect(rules.actionError('cancel', 'Done')).toMatch(/Cannot/);
    expect(rules.actionError('cancel', 'Canceled')).toMatch(/Cannot/);
  });
  test('there is no Approved step', () => {
    expect(rules.ACTION_FROM.approve).toBeUndefined();
  });
});

describe('total requested volume', () => {
  test('daily volume x number of days', () => {
    expect(rules.totalVolume(150, 7)).toBe(1050);
    expect(rules.totalVolume(0, 7)).toBeNull();
    expect(rules.totalVolume(150, 0)).toBeNull();
  });
});

describe('assessment and review notes', () => {
  test('expired or missing assessments are not current', () => {
    expect(rules.assessmentCurrent(current)).toBe(true);
    expect(rules.assessmentCurrent(null)).toBe(false);
    expect(rules.assessmentCurrent({ ...current, periodEnd: new Date(Date.now() - day) })).toBe(false);
  });
  test('notes flag a missing assessment, documents and a shortage; they never decide', () => {
    const request = { requestedQuantityMl: 500 };
    const notes = rules.reviewNotes({ request, assessment: null, availableMl: 100, hasPrescription: false, hasClinicalAbstract: false });
    expect(notes.join(' ')).toMatch(/no current milk assessment/);
    expect(notes.join(' ')).toMatch(/prescription/);
    expect(notes.join(' ')).toMatch(/Short by 400 mL/);
    expect(rules.reviewNotes({ request, assessment: current, availableMl: 1000, hasPrescription: true, hasClinicalAbstract: true })).toEqual([]);
  });
});

describe('batch volume eligibility for reservation', () => {
  const ok = { status: 'Approved', stage: 'PasteurizedForDispensing', availableVolumeMl: 800, expiration: { expirationDate: new Date(Date.now() + 30 * day) } };
  test('only approved Stage D batches, unexpired, with enough unreserved volume', () => {
    expect(rules.batchProblem(ok, 500)).toBeNull();
    expect(rules.batchProblem(ok, 900)).toMatch(/only 800 mL left/);
    expect(rules.batchProblem({ ...ok, availableVolumeMl: 0 }, 100)).toMatch(/no volume left/);
    expect(rules.batchProblem({ ...ok, status: 'PendingApproval', stage: 'PasteurizedAwaitingCulture' }, 100)).toMatch(/not approved/);
    expect(rules.batchProblem({ ...ok, stage: 'RawForPasteurization' }, 100)).toMatch(/not approved/);
    expect(rules.batchProblem({ ...ok, expiration: { expirationDate: new Date(Date.now() - day) } }, 100)).toMatch(/expired/);
    expect(rules.batchProblem(null, 100)).toMatch(/not found/);
  });
});

describe('reservation check', () => {
  test('a selection short of the requested volume reserves nothing', () => {
    const r = rules.reservationCheck([{ code: 'B1', volumeMl: 300, ok: true }], 500);
    expect(r.shortMl).toBe(200);
    expect(r.errors.join()).toMatch(/200 mL short/);
  });
  test('exactly the requested volume passes; more is refused', () => {
    const r = rules.reservationCheck([{ code: 'B1', volumeMl: 300, ok: true }, { code: 'B2', volumeMl: 200, ok: true }], 500);
    expect(r.errors).toEqual([]);
    expect(r.selectedMl).toBe(500);
    expect(rules.reservationCheck([{ code: 'B1', volumeMl: 550, ok: true }], 500).errors.join()).toMatch(/more than/);
  });
  test('an unavailable batch is reported', () => {
    expect(rules.reservationCheck([{ code: 'B1', volumeMl: 600, ok: false, reason: 'expired' }], 500).errors.join()).toMatch(/B1: expired/);
  });
});

describe('request validators', () => {
  test('daily volume and days are required; inpatient needs facility and ward', () => {
    expect(v.createRequest.safeParse({ requestType: 'Outpatient', dailyVolumeMl: 150 }).success).toBe(false);
    expect(v.createRequest.safeParse({ requestType: 'Inpatient', dailyVolumeMl: 150, durationDays: 3 }).success).toBe(false);
    expect(v.createRequest.safeParse({ requestType: 'Inpatient', dailyVolumeMl: 150, durationDays: 3, facility: 'PCGH', ward: 'NICU' }).success).toBe(true);
  });
  test('dispensing needs quantity and method; cancel and hand-over need their fields', () => {
    expect(v.dispense.safeParse({ method: 'Pickup' }).success).toBe(false);
    expect(v.dispense.safeParse({ method: 'Pickup', dispensedQuantityMl: '500' }).success).toBe(true);
    expect(v.reason.safeParse({ reason: '' }).success).toBe(false);
    expect(v.handover.safeParse({ quantityReceivedMl: '500' }).success).toBe(false);
    expect(v.handover.safeParse({ receivedByName: 'Ana Cruz', relationship: 'Mother', quantityReceivedMl: '500' }).success).toBe(true);
  });
  test('reservation takes volume per approved batch', () => {
    expect(v.reserve.safeParse({ allocations: [] }).success).toBe(false);
    expect(v.reserve.safeParse({ allocations: [{ batchId: '507f1f77bcf86cd799439011', quantityMl: 0 }] }).success).toBe(false);
    expect(v.reserve.safeParse({ allocations: [{ batchId: '507f1f77bcf86cd799439011', quantityMl: 250 }] }).success).toBe(true);
  });
});
