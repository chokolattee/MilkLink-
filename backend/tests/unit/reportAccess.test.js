// Report Access Management: per-report actions and backend permission rules.
const p = require('../../utils/permissions');
const r = require('../../utils/reportRules');

const V = p.PERMISSIONS_VERSION;
const account = (role, grants, reportAccess) => ({ role, permissionsVersion: V, permissions: grants, reportAccess });
const assigned = (reports, actions) => ({
  assignments: reports.map((key) => ({ key, actions })),
  updatedAt: new Date(),
});
const reportsModule = ['reports', 'reports:view'];

describe('report catalogue', () => {
  test('every report belongs to exactly one category', () => {
    const listed = r.REPORT_CATEGORIES.flatMap((c) => c.reports);
    expect(new Set(listed).size).toBe(listed.length);
    expect(listed.sort()).toEqual(r.REPORTS.map((x) => x.key).sort());
  });
});

describe('per-report assignments', () => {
  test.each(['donor-registration', 'recipient-application', 'milk-request'])('%s can be assigned alone', (key) => {
    const user = account('Staff', reportsModule, assigned([key], ['view', 'generate']));
    expect(r.reportsFor(user).map((report) => report.key)).toEqual([key]);
  });

  test('only assigned reports are listed and runnable', () => {
    const user = account('Staff', reportsModule, assigned(['donor-registration', 'milk-request'], ['view', 'generate']));
    expect(r.reportsFor(user).map((x) => x.key)).toEqual(['donor-registration', 'milk-request']);
    expect(r.canRunReport(user, 'recipient-application')).toBe(false);
    expect(r.canRunReport(user, 'milk-request')).toBe(true);
  });

  test('view-only allows listing but not generating, printing, exporting or saving', () => {
    const user = account('Staff', reportsModule, assigned(['donor-registration'], ['view']));
    expect(r.reportsFor(user).map((x) => x.key)).toEqual(['donor-registration']);
    expect(r.canReportAction(user, 'generate', 'donor-registration')).toBe(false);
    expect(r.canReportAction(user, 'print', 'donor-registration')).toBe(false);
    expect(r.canReportAction(user, 'export-pdf', 'donor-registration')).toBe(false);
    expect(r.canReportAction(user, 'save', 'donor-registration')).toBe(false);
  });

  test('PDF, Excel, CSV and print permissions are independent', () => {
    const user = account('Admin', reportsModule, assigned(
      ['recipient-application'],
      ['view', 'generate', 'print', 'export-pdf', 'export-csv'],
    ));
    expect(r.canReportAction(user, 'print', 'recipient-application')).toBe(true);
    expect(r.canReportAction(user, r.FORMAT_ACTIONS.pdf, 'recipient-application')).toBe(true);
    expect(r.canReportAction(user, r.FORMAT_ACTIONS.xlsx, 'recipient-application')).toBe(false);
    expect(r.canReportAction(user, r.FORMAT_ACTIONS.csv, 'recipient-application')).toBe(true);
  });

  test('saving is independent from export formats', () => {
    const user = account('Staff', reportsModule, assigned(['inventory', 'batch'], ['view', 'generate', 'save']));
    expect(r.canReportAction(user, 'save', 'inventory')).toBe(true);
    expect(r.canReportAction(user, 'export-pdf', 'inventory')).toBe(false);
    expect(r.canReportAction(user, 'export-excel', 'inventory')).toBe(false);
    expect(r.canReportAction(user, 'saved-delete')).toBe(true);
  });

  test('Generate does not grant Save', () => {
    const user = account('Staff', reportsModule, assigned(['milk-request'], ['view', 'generate']));
    expect(r.canReportAction(user, 'generate', 'milk-request')).toBe(true);
    expect(r.canReportAction(user, 'save', 'milk-request')).toBe(false);
  });

  test('a disabled Reports module makes every assignment inactive', () => {
    const user = account('Staff', [], assigned(['inventory'], ['view', 'generate', 'export-pdf']));
    expect(r.canRunReport(user, 'inventory')).toBe(false);
    expect(r.reportActionsFor(user, 'inventory')).toEqual([]);
    expect(r.reportsFor(user)).toEqual([]);
  });

  test('reports without View are not listed', () => {
    const user = account('Staff', reportsModule, assigned(['inventory'], ['generate']));
    expect(r.canRunReport(user, 'inventory')).toBe(true);
    expect(r.reportsFor(user)).toEqual([]);
  });
});

describe('unassigned accounts retain module-based access', () => {
  test('legacy reports and export permissions remain compatible', () => {
    const legacy = account('Staff', [...reportsModule, 'reports:export', 'storage', 'storage:view']);
    expect(r.canRunReport(legacy, 'inventory')).toBe(true);
    expect(r.canRunReport(legacy, 'milk-request')).toBe(false);
    expect(r.reportActionsOf(legacy)).toEqual(['view', 'generate', 'export-pdf', 'export-excel', 'export-csv', 'filter']);
  });
});

describe('SuperAdmin', () => {
  test('opens every report with every report and saved-report action', () => {
    const su = { role: 'SuperAdmin' };
    expect(r.reportsFor(su)).toHaveLength(r.REPORTS.length);
    expect(r.reportActionsOf(su)).toEqual([...r.REPORT_ACTION_KEYS, 'filter', 'saved-view', 'saved-delete']);
  });
});
