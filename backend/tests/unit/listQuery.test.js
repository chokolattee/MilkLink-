const { sortFrom } = require('../../utils/query');
const { pagination, z } = require('../../validators/common');
const { listRequests } = require('../../validators/requestValidators');

const allowed = { requestDate: 'requestDate', childName: 'childName' };
const fallback = { requestDate: -1 };

describe('sortFrom (UI-3 table sorting)', () => {
  test('ascending and descending map through the allow-list', () => {
    expect(sortFrom('childName', allowed, fallback)).toEqual({ childName: 1, _id: 1 });
    expect(sortFrom('-requestDate', allowed, fallback)).toEqual({ requestDate: -1, _id: -1 });
  });

  test('unknown or private fields fall back to the default', () => {
    expect(sortFrom('patientSnapshot.diagnosis', allowed, fallback)).toBe(fallback);
    expect(sortFrom('-passwordHash', allowed, fallback)).toBe(fallback);
    expect(sortFrom(undefined, allowed, fallback)).toBe(fallback);
    expect(sortFrom('', allowed, fallback)).toBe(fallback);
  });
});

describe('sort query validation', () => {
  const schema = z.object({ ...pagination });

  test('accepts field names and a leading minus', () => {
    expect(schema.safeParse({ sort: '-requestDate' }).success).toBe(true);
    expect(schema.safeParse({ sort: 'guardian.lastName' }).success).toBe(true);
  });

  test('rejects operators and injection attempts', () => {
    expect(schema.safeParse({ sort: '$where' }).success).toBe(false);
    expect(schema.safeParse({ sort: 'a b' }).success).toBe(false);
    expect(schema.safeParse({ sort: '--x' }).success).toBe(false);
  });

  test('request list keeps sort and accepts the new facility and date filters', () => {
    const r = listRequests.safeParse({ sort: '-requestDate', facility: 'Ward', from: '2026-01-01', to: '2026-12-31' });
    expect(r.success).toBe(true);
    expect(r.data.sort).toBe('-requestDate');
    expect(r.data.from).toBeInstanceOf(Date);
  });
});
