const {
  REPORTS,
  canRunReport,
  reportsFor,
  resolveRange,
  csvCell,
  toCsv,
  displayValue,
  exportFileName,
  percent,
} = require('../../utils/reportRules');
const v = require('../../validators/reportValidators');

const admin = { role: 'Admin' };
const staff = (...permissions) => ({ role: 'Staff', permissions });
const donor = { role: 'Donor', permissions: [] };

describe('report catalogue', () => {
  test('covers every report the specification lists', () => {
    expect(REPORTS.map((r) => r.key)).toEqual([
      'donor-registration',
      'donor-eligibility',
      'donor-screening',
      'recipient-registration',
      'recipient-application',
      'donation-collection',
      'outpost',
      'inventory',
      'laboratory',
      'pasteurization',
      'batch',
      'milk-request',
      'inpatient-outpatient',
      'requested-approved-dispensed',
      'staff-activity',
      'delivery',
    ]);
  });
  test('keys are unique', () => {
    expect(new Set(REPORTS.map((r) => r.key)).size).toBe(REPORTS.length);
  });
});

describe('report access', () => {
  test('admins can run every report', () => {
    expect(reportsFor(admin)).toHaveLength(REPORTS.length);
  });
  test('donors and recipients get no reports', () => {
    expect(reportsFor(donor)).toEqual([]);
    expect(reportsFor({ role: 'Recipient' })).toEqual([]);
  });
  test('staff see only reports matching their permissions', () => {
    const lab = staff('laboratory.manage');
    expect(canRunReport(lab, 'laboratory')).toBe(true);
    expect(canRunReport(lab, 'donor-screening')).toBe(true);
    expect(canRunReport(lab, 'milk-request')).toBe(false);
    expect(canRunReport(lab, 'donor-registration')).toBe(false);
  });
  test('staff activity is for admins only', () => {
    expect(canRunReport(staff('requests.manage', 'donors.manage', 'inventory.manage'), 'staff-activity')).toBe(false);
    expect(canRunReport(admin, 'staff-activity')).toBe(true);
  });
  test('unknown reports are refused', () => {
    expect(canRunReport(admin, 'everything')).toBe(false);
    expect(canRunReport(null, 'inventory')).toBe(false);
  });
});

describe('date range', () => {
  const now = new Date('2026-06-30T04:00:00Z');
  test('defaults to the last 30 days', () => {
    const r = resolveRange({}, now);
    expect(r.to).toEqual(now);
    expect((r.to - r.from) / 86400000).toBe(30);
  });
  test('plain dates cover whole days in Manila time', () => {
    const r = resolveRange({ from: '2026-06-01', to: '2026-06-30' }, now);
    expect(r.from.toISOString()).toBe('2026-05-31T16:00:00.000Z');
    expect(r.to.toISOString()).toBe('2026-06-30T15:59:59.999Z');
  });
  test('rejects reversed, invalid and oversized ranges', () => {
    expect(resolveRange({ from: '2026-06-30', to: '2026-06-01' }).error).toBeDefined();
    expect(resolveRange({ from: 'nope' }).error).toBeDefined();
    expect(resolveRange({ from: '2020-01-01', to: '2026-01-01' }).error).toBeDefined();
  });
});

describe('CSV export', () => {
  test('quotes commas, quotes and line breaks', () => {
    expect(csvCell('Santos, Ana')).toBe('"Santos, Ana"');
    expect(csvCell('say "hi"')).toBe('"say ""hi"""');
    expect(csvCell('a\nb')).toBe('"a\nb"');
  });
  test('neutralises spreadsheet formulas', () => {
    expect(csvCell('=HYPERLINK("x")')).toBe('"\'=HYPERLINK(""x"")"');
    expect(csvCell('+63917')).toBe("'+63917");
    expect(csvCell('@SUM(A1)')).toBe("'@SUM(A1)");
    expect(csvCell(-5)).toBe('-5'); // real numbers stay numbers
  });
  test('writes a BOM, a header row and one line per record', () => {
    const csv = toCsv(
      [
        { key: 'code', label: 'Code' },
        { key: 'ml', label: 'Volume (mL)', type: 'number' },
      ],
      [{ code: 'D-1', ml: 120 }, { code: 'D-2' }]
    );
    expect(csv.charCodeAt(0)).toBe(0xfeff);
    expect(csv.slice(1).split('\r\n')).toEqual(['Code,Volume (mL)', 'D-1,120', 'D-2,', '']);
  });
  test('dates are shown in Manila time', () => {
    expect(displayValue('2026-06-30T17:00:00Z', 'date')).toBe('2026-07-01');
    expect(displayValue(null, 'date')).toBe('');
  });
  test('file names carry the report and period', () => {
    const name = exportFileName('inventory', { from: new Date('2026-06-01T00:00:00+08:00'), to: new Date('2026-06-30T12:00:00+08:00') }, 'csv');
    expect(name).toBe('milklink-inventory-2026-06-01-to-2026-06-30.csv');
  });
  test('percent handles zero totals', () => {
    expect(percent(5, 10)).toBe(50);
    expect(percent(5, 0)).toBeNull();
  });
});

describe('report validators', () => {
  test('accepts known report keys only', () => {
    expect(v.keyParam.safeParse({ key: 'inventory' }).success).toBe(true);
    expect(v.keyParam.safeParse({ key: '../users' }).success).toBe(false);
  });
  test('filter codes cannot carry query operators', () => {
    expect(v.runQuery.safeParse({ donor: 'DN-2026-0001' }).success).toBe(true);
    expect(v.runQuery.safeParse({ donor: '{"$ne":null}' }).success).toBe(false);
  });
  test('export format must be csv, xlsx or pdf', () => {
    expect(v.exportBody.safeParse({ format: 'pdf' }).success).toBe(true);
    expect(v.exportBody.safeParse({ format: 'html' }).success).toBe(false);
  });
});
