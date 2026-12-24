const rules = require('../../utils/workflowRules');
const av = require('../../validators/applicationValidators');
const qr = require('../../services/qrService');

const day = 86400000;

describe('postpartum eligibility', () => {
  const now = new Date('2026-06-15T12:00:00Z');
  test('within the period is eligible', () => {
    const r = rules.postpartumEligibility([{ dateOfBirth: new Date('2026-01-10') }], 12, now);
    expect(r.eligible).toBe(true);
    expect(r.reason).toBeNull();
  });
  test('a child one year old or older is not eligible, with a reason', () => {
    const r = rules.postpartumEligibility([{ dateOfBirth: new Date('2025-06-15T00:00:00Z') }], 12, now);
    expect(r.eligible).toBe(false);
    expect(r.reason).toMatch(/1 year/);
  });
  test('the youngest child decides', () => {
    const r = rules.postpartumEligibility([{ dateOfBirth: new Date('2020-01-01') }, { dateOfBirth: new Date('2026-03-01') }], 12, now);
    expect(r.eligible).toBe(true);
  });
  test('no recorded date never decides', () => {
    const r = rules.postpartumEligibility([], 12, now);
    expect(r.unknown).toBe(true);
    expect(r.eligible).toBe(false);
  });
  test('the period is configurable', () => {
    expect(rules.postpartumEligibility([{ dateOfBirth: new Date('2025-10-01') }], 6, now).eligible).toBe(false);
  });
});

describe('screening decision', () => {
  test('deferral and disqualification need remarks', () => {
    for (const s of ['TemporarilyDeferred', 'PermanentlyDeferred', 'Disqualified']) {
      expect(rules.eligibilityDecisionError(s, '')).toMatch(/remarks/);
      expect(av.eligibility.safeParse({ eligibilityStatus: s }).success).toBe(false);
      expect(av.eligibility.safeParse({ eligibilityStatus: s, notes: 'Reason' }).success).toBe(true);
    }
  });
  test('qualified remarks are optional', () => {
    expect(rules.eligibilityDecisionError('Qualified')).toBeNull();
    expect(av.eligibility.safeParse({ eligibilityStatus: 'Qualified' }).success).toBe(true);
  });
  test('old statuses are no longer accepted', () => {
    expect(av.eligibility.safeParse({ eligibilityStatus: 'Eligible' }).success).toBe(false);
  });
  test('only pending or qualified donors may request pickups', () => {
    expect(rules.canRequestPickup('Pending')).toBe(true);
    expect(rules.canRequestPickup('Qualified')).toBe(true);
    expect(rules.canRequestPickup('TemporarilyDeferred')).toBe(false);
    expect(rules.canRequestPickup('Disqualified')).toBe(false);
  });
});

describe('donation stages', () => {
  test('pickup requests stay pending until reviewed', () => {
    expect(rules.pickupRequestStage({ status: 'Requested' }, 'Qualified', true)).toBe('PendingPickupRequest');
    expect(rules.pickupRequestStage({ status: 'Rejected' }, 'Qualified', true)).toBe('Rejected');
  });
  test('donor screening progress comes before collection', () => {
    expect(rules.pickupRequestStage({ status: 'Scheduled' }, 'Pending', false)).toBe('PendingDonorBloodScreening');
    expect(rules.pickupRequestStage({ status: 'Scheduled' }, 'Pending', true)).toBe('DonorScreening');
    expect(rules.pickupRequestStage({ status: 'Scheduled' }, 'TemporarilyDeferred', true)).toBe('DonorDeferred');
    expect(rules.pickupRequestStage({ status: 'Scheduled' }, 'Qualified', true)).toBe('PendingMilkCollection');
  });
  test('only a Qualified donor\'s collected milk goes on to pasteurization', () => {
    expect(rules.collectedDonationStage('Qualified', true)).toBe('ScheduledForPasteurization');
    expect(rules.collectedDonationStage('Pending', true)).toBe('DonorScreening');
    expect(rules.collectedDonationStage('Pending', false)).toBe('PendingDonorBloodScreening');
    expect(rules.collectedDonationStage('PermanentlyDeferred', true)).toBe('DonorDeferred');
    expect(rules.collectedDonationStage('Disqualified', true)).toBe('DonorDisqualified');
    for (const s of ['DonorScreening', 'PendingDonorBloodScreening', 'DonorDeferred', 'DonorDisqualified']) expect(rules.AWAITING_DONOR_STAGES).toContain(s);
  });
});

describe('dispensing', () => {
  const ok = { status: 'Approved', stage: 'PasteurizedForDispensing', availableVolumeMl: 100, expiration: { expirationDate: new Date(Date.now() + 30 * day) } };
  test('only Stage D, approved, unexpired batch volume can be dispensed', () => {
    expect(rules.dispenseProblem(ok, 100)).toBeNull();
    expect(rules.dispenseProblem({ ...ok, stage: 'PasteurizedAwaitingCulture' }, 50)).toMatch(/not approved/);
    expect(rules.dispenseProblem({ ...ok, expiration: { expirationDate: new Date(Date.now() - day) } }, 50)).toMatch(/expired/);
    expect(rules.dispenseProblem({ ...ok, status: 'Rejected', stage: null }, 50)).toMatch(/not approved/);
  });
  test('masked donor names show initials only', () => {
    expect(rules.maskName('Maria Clara', 'Santos')).toBe('M. C. S.');
    expect(rules.maskName()).toBeNull();
  });
});

describe('expiration and volume', () => {
  test('shelf life in months from the pasteurization date', () => {
    const exp = rules.expirationFromShelfLife(new Date(2026, 0, 31), 1);
    expect(exp.getMonth()).toBe(1);
    expect(exp.getDate()).toBe(28);
    expect(rules.expirationFromShelfLife(new Date(), 0)).toBeNull();
  });
  test('shelf-life state', () => {
    const now = new Date();
    expect(rules.shelfLife(new Date(now.getTime() - day), 3, now).state).toBe('Expired');
    expect(rules.shelfLife(new Date(now.getTime() + 2 * day), 3, now).state).toBe('NearExpiration');
    expect(rules.shelfLife(new Date(now.getTime() + 30 * day), 3, now).state).toBe('Ok');
    expect(rules.shelfLife(null, 3, now).state).toBe('NoDate');
  });
  test('total volume converts; donations are never split into portions', () => {
    expect(rules.toMl(1.2, 'L')).toBe(1200);
    expect(rules.toMl(350, 'mL')).toBe(350);
    expect(rules.splitIntoPortions).toBeUndefined();
  });
});

describe('batch QR payload', () => {
  const batchQr = require('../../services/batchQrService');
  test('batch codes carry only a random token', () => {
    expect(batchQr.parsePayload(`${batchQr.QR_PREFIX}${'b'.repeat(32)}`)).toBe('b'.repeat(32));
    expect(batchQr.parsePayload('milklink:batch:507f1f77bcf86cd799439011')).toBeNull();
    expect(batchQr.parsePayload('MB-2026-0001')).toBeNull();
  });
  test('new batches get a token on creation that edits never replace', async () => {
    const { MilkBatch } = require('../../models');
    const b = new MilkBatch({ batchNumber: 'MB-TEST-1' });
    await b.validate(); // runs the pre('validate') hook that issues the token
    const token = b.qrToken;
    expect(token).toMatch(/^[A-Za-z0-9_-]{32}$/);
    b.notes = 'edited';
    await b.validate();
    expect(b.qrToken).toBe(token);
    expect(JSON.stringify(b.toJSON())).not.toContain(token);
  });
  test('donations and donor profiles get their own permanent token on creation', async () => {
    const { Donation, Donor } = require('../../models');
    const d = new Donation({ donationCode: 'DO-TEST-1' });
    await d.validate().catch(() => {});
    expect(d.qrToken).toMatch(/^[A-Za-z0-9_-]{32}$/);
    expect(JSON.stringify(d.toJSON())).not.toContain(d.qrToken);
    const p = new Donor({ donorCode: 'DN-TEST-1' });
    await p.validate().catch(() => {});
    expect(p.qrToken).toMatch(/^[A-Za-z0-9_-]{32}$/);
    expect(JSON.stringify(p.toJSON())).not.toContain(p.qrToken);
  });
  test('donation codes carry only a random token', () => {
    const t = 'd'.repeat(32);
    expect(batchQr.DONATION_PREFIX).toBe('milklink:donation:');
    expect(batchQr.parsePayload(`milklink:donation:${t}`)).toBeNull(); // a donation code is not a batch code
  });
});

describe('donation inventory locks', () => {
  test('volume cannot change once the donation is in a batch', async () => {
    const { Donation } = require('../../models');
    const mongoose = require('mongoose');
    const d = new Donation({
      donationCode: 'DO-TEST-2', donor: new mongoose.Types.ObjectId(), collectionDate: new Date(), totalVolume: 500, volumeUnit: 'mL',
      totalVolumeMl: 500, donationStage: 'ScheduledForPasteurization', milkStage: 'RawForPasteurization',
    });
    await d.validate();
    d.isNew = false;
    d.batch = new mongoose.Types.ObjectId();
    d.totalVolumeMl = 600;
    await expect(d.validate()).rejects.toThrow(/cannot be changed/);
  });
  test('batch membership is fixed after creation', async () => {
    const { MilkBatch } = require('../../models');
    const mongoose = require('mongoose');
    const b = new MilkBatch({ batchNumber: 'MB-TEST-3', donations: [new mongoose.Types.ObjectId()] });
    await b.validate();
    b.isNew = false;
    b.donations.push(new mongoose.Types.ObjectId());
    await expect(b.validate()).rejects.toThrow(/cannot be changed/);
  });
});

describe('QR permanence', () => {
  const { assertQrUpdateAllowed } = require('../../utils/qrPermanence');
  const T = 'c'.repeat(32);
  const blocked = (fn) => expect(fn).toThrow(expect.objectContaining({ status: 409, code: 'QR_PERMANENT' }));

  test('saving an existing batch or account with a changed token is rejected', async () => {
    const { MilkBatch, User } = require('../../models');
    const b = new MilkBatch({ batchNumber: 'MB-TEST-2' });
    await b.validate();
    b.isNew = false; // now an existing record
    b.qrToken = T;
    await expect(b.validate()).rejects.toMatchObject({ code: 'QR_PERMANENT' });

    const u = new User({ email: 'qr@test.local' });
    u.isNew = false;
    u.qrToken = T;
    await expect(u.validate()).rejects.toMatchObject({ code: 'QR_PERMANENT' });
  });

  test('a new donor or recipient account gets its token once, on creation', async () => {
    const { User } = require('../../models');
    const mongoose = require('mongoose');
    const u = new User({ email: 'donor@test.local', donor: new mongoose.Types.ObjectId() });
    await u.validate().catch(() => {}); // other required fields do not matter here
    expect(u.qrToken).toMatch(/^[A-Za-z0-9_-]{32}$/);
  });

  test('updates may only fill a missing token, never replace, clear or move one', () => {
    // Allowed: unrelated updates, and fill-only issuing of a missing token.
    expect(() => assertQrUpdateAllowed({ _id: 1 }, { $set: { notes: 'x' } })).not.toThrow();
    expect(() => assertQrUpdateAllowed({ _id: 1, qrToken: null }, { $set: { qrToken: T, qrTokenIssuedAt: new Date() } })).not.toThrow();
    // Rejected: replace, clear, rename, replacement documents and bulk updates.
    blocked(() => assertQrUpdateAllowed({ _id: 1 }, { $set: { qrToken: T } }));
    blocked(() => assertQrUpdateAllowed({ _id: 1 }, { qrToken: T }));
    blocked(() => assertQrUpdateAllowed({ _id: 1 }, { $unset: { qrToken: 1 } }));
    blocked(() => assertQrUpdateAllowed({ _id: 1, qrToken: null }, { $unset: { qrToken: 1 } }));
    blocked(() => assertQrUpdateAllowed({ _id: 1 }, { $rename: { qrToken: 'oldQr' } }));
    blocked(() => assertQrUpdateAllowed({ _id: 1 }, { $set: { qrTokenIssuedAt: new Date() } }));
    blocked(() => assertQrUpdateAllowed({ qrToken: null }, { $set: { qrToken: T } }, { many: true }));
  });

  test('profile codes cannot be replaced through the API service', async () => {
    const audit = require('../../services/auditService');
    const spy = jest.spyOn(audit, 'log').mockResolvedValue();
    await expect(qr.rejectRegenerate({ user: { _id: 'u1' } })).rejects.toMatchObject({ status: 409, code: 'QR_PERMANENT' });
    expect(spy).toHaveBeenCalledWith(expect.objectContaining({ action: 'profile.qr_replace_rejected' }));
    spy.mockRestore();
  });
});

describe('profile QR payload', () => {
  test('only random tokens are accepted, never ids or personal data', () => {
    expect(qr.parsePayload(`${qr.QR_PREFIX}${'a'.repeat(32)}`)).toBe('a'.repeat(32));
    expect(qr.parsePayload('507f1f77bcf86cd799439011')).toBeNull();
    expect(qr.parsePayload('milklink:profile:09171234567')).toBeNull();
    expect(qr.parsePayload('')).toBeNull();
  });
});
