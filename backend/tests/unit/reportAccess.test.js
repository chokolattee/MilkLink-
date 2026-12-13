// Report Access Management: assigned reports and independently controlled report actions.
const p = require('../../utils/permissions');
const r = require('../../utils/reportRules');

const V = p.PERMISSIONS_VERSION;
const account = (role, grants, reportAccess) => ({ role, permissionsVersion: V, permissions: grants, reportAccess });
const assigned = (reports, actions) => ({ reports, actions, updatedAt: new Date() });

describe('report catalogue', () => {
  test('every report belongs to exactly one category', () => {
    const listed = r.REPORT_CATEGORIES.flatMap((c) => c.reports);
    expect(new Set(listed).size).toBe(listed.length);
    expect(listed.sort()).toEqual(r.REPORTS.map((x) => x.key).sort());
  });
});

describe('assigned report access', () => {
  const donationOnly = account('Staff', ['reports', 'reports:view'], assigned(['donation-collection', 'outpost'], ['view', 'generate']));

  test('only assigned reports are listed and runnable', () => {
    expect(r.reportsFor(donationOnly).map((x) => x.key)).toEqual(['donation-collection', 'outpost']);
    expect(r.canRunReport(donationOnly, 'inventory')).toBe(false);
    expect(r.canRunReport(donationOnly, 'outpost')).toBe(true);
  });

  test('view without export cannot download any format', () => {
    expect(r.canReportAction(donationOnly, 'generate')).toBe(true);
    expect(r.canReportAction(donationOnly, 'export-pdf')).toBe(false);
    expect(r.canReportAction(donationOnly, 'export-excel')).toBe(false);
    expect(r.canReportAction(donationOnly, 'save')).toBe(false);
  });

  test('PDF export without Excel export', () => {
    const pdf = account('Admin', ['reports', 'reports:view'], assigned(['inventory'], ['view', 'export-pdf']));
    expect(r.canReportAction(pdf, r.FORMAT_ACTIONS.pdf)).toBe(true);
    expect(r.canReportAction(pdf, r.FORMAT_ACTIONS.xlsx)).toBe(false);
    expect(r.canReportAction(pdf, r.FORMAT_ACTIONS.csv)).toBe(false);
  });

  test('the Reports module is still required', () => {
    const noModule = account('Staff', [], assigned(['inventory'], ['view', 'generate']));
    expect(r.canRunReport(noModule, 'inventory')).toBe(false);
    expect(r.reportsFor(noModule)).toEqual([]);
  });

  test('without the view action no report is listed', () => {
    const noView = account('Staff', ['reports', 'reports:view'], assigned(['inventory'], ['generate']));
    expect(r.reportsFor(noView)).toEqual([]);
  });
});

describe('accounts not yet assigned keep the earlier rule', () => {
  test('reports follow module permissions; exports follow reports:export; no saving', () => {
    const legacy = account('Staff', ['reports', 'reports:view', 'reports:export', 'storage', 'storage:view']);
    expect(r.canRunReport(legacy, 'inventory')).toBe(true);
    expect(r.canRunReport(legacy, 'milk-request')).toBe(false);
    expect(r.reportActionsOf(legacy)).toEqual(['view', 'generate', 'filter', 'export-pdf', 'export-excel']);
  });
});

describe('SuperAdmin', () => {
  test('opens every report with every action', () => {
    const su = { role: 'SuperAdmin' };
    expect(r.reportsFor(su)).toHaveLength(r.REPORTS.length);
    expect(r.reportActionsOf(su)).toEqual(r.REPORT_ACTION_KEYS);
  });
});
