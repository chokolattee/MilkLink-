// Phase 10: report catalogue, access rules and CSV formatting.
// Pure (no env or database imports) so unit tests can load it directly.
const { hasPermission } = require('./permissions');

const MAX_ROWS = 5000;
const DEFAULT_RANGE_DAYS = 30;
const MAX_RANGE_DAYS = 731;

/**
 * Each report lists the permissions that may run it (SuperAdmin always may)
 * and the filters it accepts. Old module-level names map to new grants.
 */
const REPORTS = [
  { key: 'donor-registration', title: 'Donor Registration', permissions: ['donors.manage'], filters: ['status'] },
  { key: 'donor-eligibility', title: 'Donor Eligibility', permissions: ['donors.manage'], filters: ['status'] },
  { key: 'donor-screening', title: 'Donor Screening', permissions: ['donors.manage', 'laboratory.manage'], filters: ['donor', 'status'] },
  { key: 'recipient-registration', title: 'Recipient Registration', permissions: ['recipients.manage'], filters: ['status'] },
  { key: 'recipient-application', title: 'Recipient Application', permissions: ['recipients.manage'], filters: ['recipient', 'status'] },
  {
    key: 'donation-collection',
    title: 'Donation and Collection',
    permissions: ['collection.manage', 'donors.manage'],
    filters: ['outpost', 'donor', 'staff', 'status'],
  },
  { key: 'outpost', title: 'Outpost', permissions: ['collection.manage'], filters: ['outpost'] },
  {
    key: 'inventory',
    title: 'Inventory',
    permissions: ['inventory.manage', 'storage.manage'],
    filters: ['facility', 'batch', 'status'],
  },
  { key: 'laboratory', title: 'Laboratory', permissions: ['laboratory.manage'], filters: ['batch', 'status'] },
  { key: 'pasteurization', title: 'Pasteurization', permissions: ['pasteurization.manage'], filters: ['batch', 'status'] },
  {
    key: 'batch',
    title: 'Batch',
    permissions: ['pasteurization.manage', 'laboratory.manage', 'inventory.manage'],
    filters: ['batch', 'staff', 'status'],
  },
  { key: 'milk-request', title: 'Milk Request', permissions: ['requests.manage'], filters: ['facility', 'recipient', 'status'] },
  { key: 'inpatient-outpatient', title: 'Inpatient and Outpatient', permissions: ['requests.manage'], filters: ['facility'] },
  {
    key: 'requested-approved-dispensed',
    title: 'Requested vs. Reserved vs. Dispensed',
    permissions: ['requests.manage', 'inventory.manage'],
    filters: ['facility', 'recipient'],
  },
  // Staff activity is audit data: Audit Logs access is required.
  { key: 'staff-activity', title: 'Staff Activity', permissions: ['audit-logs:view'], filters: ['staff'] },
  { key: 'delivery', title: 'Delivery', permissions: ['delivery.manage', 'requests.manage'], filters: ['facility', 'staff', 'status'] },
];

/** Report categories, in display order. Every report belongs to one. */
const REPORT_CATEGORIES = [
  { key: 'donors', title: 'Donor Reports', reports: ['donor-registration', 'donor-eligibility', 'donor-screening'] },
  { key: 'recipients', title: 'Recipient Reports', reports: ['recipient-registration', 'recipient-application'] },
  { key: 'collection', title: 'Donation and Collection Reports', reports: ['donation-collection', 'outpost'] },
  { key: 'inventory', title: 'Inventory and Processing Reports', reports: ['inventory', 'laboratory', 'pasteurization', 'batch'] },
  { key: 'distribution', title: 'Distribution Reports', reports: ['milk-request', 'inpatient-outpatient', 'requested-approved-dispensed', 'delivery'] },
  { key: 'administration', title: 'Administration Reports', reports: ['staff-activity'] },
];
for (const c of REPORT_CATEGORIES) for (const k of c.reports) REPORTS.find((r) => r.key === k).category = c.key;

const REPORT_ACTIONS = [
  { key: 'view', label: 'View' },
  { key: 'generate', label: 'Generate' },
  { key: 'print', label: 'Print Document' },
  { key: 'export-pdf', label: 'Export PDF' },
  { key: 'export-excel', label: 'Export Excel' },
  { key: 'export-csv', label: 'Export CSV' },
  { key: 'save', label: 'Save' },
];
const REPORT_ACTION_KEYS = REPORT_ACTIONS.map((a) => a.key);
const LEGACY_REPORT_ACTION_KEYS = [...REPORT_ACTION_KEYS, 'filter', 'saved-view', 'saved-delete'];
const FORMAT_ACTIONS = { pdf: 'export-pdf', xlsx: 'export-excel', csv: 'export-csv' };

const byKey = Object.fromEntries(REPORTS.map((r) => [r.key, r]));

const isSuper = (user) => user?.role === 'SuperAdmin';

/** True once SuperAdmin has assigned this account's report access. */
function hasAssignedAccess(user) {
  return Boolean(user?.reportAccess?.updatedAt);
}

function legacyAssignedActions(user, key) {
  const access = user.reportAccess;
  if (!(access.reports || []).includes(key)) return [];
  const actions = new Set(access.actions || []);
  const out = REPORT_ACTION_KEYS.filter((action) => actions.has(action));
  if (actions.has('export-excel')) out.push('export-csv');
  return out;
}

function reportActionsFor(user, key) {
  if (!user || !byKey[key]) return [];
  if (isSuper(user)) return [...REPORT_ACTION_KEYS];
  if (!hasPermission(user, 'reports:view')) return [];
  if (hasAssignedAccess(user)) {
    if (Array.isArray(user.reportAccess.assignments)) {
      return user.reportAccess.assignments.find((entry) => entry.key === key)?.actions || [];
    }
    return legacyAssignedActions(user, key);
  }
  if (!hasPermission(user, ...byKey[key].permissions)) return [];
  const legacy = ['view', 'generate'];
  if (hasPermission(user, 'reports:export')) legacy.push('export-pdf', 'export-excel', 'export-csv');
  return legacy;
}

function reportActionsOf(user) {
  if (!user) return [];
  if (isSuper(user)) return [...REPORT_ACTION_KEYS, 'filter', 'saved-view', 'saved-delete'];
  const actions = new Set(REPORTS.flatMap((report) => reportActionsFor(user, report.key)));
  if (hasAssignedAccess(user)) {
    if (Array.isArray(user.reportAccess.assignments)) {
      if (actions.has('view')) actions.add('saved-view');
      if (actions.has('save')) actions.add('saved-delete');
    } else {
      if ((user.reportAccess.actions || []).includes('saved-view')) actions.add('saved-view');
      if ((user.reportAccess.actions || []).includes('saved-delete')) actions.add('saved-delete');
    }
  }
  if (!hasAssignedAccess(user) && [...actions].includes('generate')) actions.add('filter');
  return [...REPORT_ACTION_KEYS, 'filter', 'saved-view', 'saved-delete'].filter((action) => actions.has(action));
}

function canReportAction(user, action, key) {
  if (action === 'saved-view' || action === 'saved-delete') return reportActionsOf(user).includes(action);
  if (!key) return reportActionsOf(user).includes(action);
  return reportActionsFor(user, key).includes(action);
}

/**
 * Needs the Reports module (reports:view). SuperAdmin passes every check;
 * Admin is checked like Staff. Once SuperAdmin assigns report access, only
 * the assigned reports are open; before that, a report needs one of its own
 * permissions.
 */
function canRunReport(user, key) {
  const def = byKey[key];
  if (!def || !user) return false;
  if (isSuper(user)) return true;
  if (!hasPermission(user, 'reports:view')) return false;
  if (hasAssignedAccess(user)) {
    if (Array.isArray(user.reportAccess.assignments)) {
      return user.reportAccess.assignments.some((entry) => entry.key === key && (entry.actions || []).length > 0);
    }
    return (user.reportAccess.reports || []).includes(key);
  }
  return def.permissions.length > 0 && hasPermission(user, ...def.permissions);
}

function reportsFor(user) {
  if (!canReportAction(user, 'view')) return [];
  // Listed in category order so the apps can show a heading per category.
  const order = REPORT_CATEGORIES.flatMap((c) => c.reports);
  return REPORTS.filter((r) => canRunReport(user, r.key) && canReportAction(user, 'view', r.key))
    .sort((a, b) => order.indexOf(a.key) - order.indexOf(b.key))
    .map(({ key, title, filters, category }) => ({
      key,
      title,
      filters,
      category,
      categoryTitle: REPORT_CATEGORIES.find((c) => c.key === category).title,
      actions: reportActionsFor(user, key),
    }));
}

/** Report keys an account may open, for the Report Access Management table. */
function assignedReportKeys(user) {
  return REPORTS.filter((r) => canRunReport(user, r.key) && reportActionsFor(user, r.key).length > 0).map((r) => r.key);
}

const PLAIN_DAY = /^\d{4}-\d{2}-\d{2}$/;

/**
 * Resolves the date range. Defaults to the last 30 days. A plain date
 * (YYYY-MM-DD) means that whole day in Asia/Manila, so the end date is
 * inclusive. Returns { from, to } or { error }.
 */
function resolveRange({ from, to } = {}, now = new Date()) {
  const asDay = (s, time) => new Date(`${s}T${time}+08:00`);
  let end = new Date(now);
  if (to) end = PLAIN_DAY.test(String(to)) ? asDay(to, '23:59:59.999') : new Date(to);
  let start = new Date(end.getTime() - DEFAULT_RANGE_DAYS * 86400000);
  if (from) start = PLAIN_DAY.test(String(from)) ? asDay(from, '00:00:00.000') : new Date(from);
  if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) return { error: 'Invalid date' };
  if (start > end) return { error: 'The start date must be on or before the end date' };
  if (end - start > MAX_RANGE_DAYS * 86400000) return { error: `The date range cannot exceed ${MAX_RANGE_DAYS} days` };
  return { from: start, to: end };
}

/** Formats one value for CSV, Excel or PDF. Dates are shown in Asia/Manila time. */
function displayValue(value, type) {
  if (value == null || value === '') return '';
  if (type === 'date') {
    const d = new Date(value);
    if (Number.isNaN(d.getTime())) return '';
    return d.toLocaleString('en-CA', { timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit' });
  }
  if (type === 'datetime') {
    const d = new Date(value);
    if (Number.isNaN(d.getTime())) return '';
    return d.toLocaleString('en-CA', { timeZone: 'Asia/Manila', year: 'numeric', month: '2-digit', day: '2-digit', hour: '2-digit', minute: '2-digit', hour12: false });
  }
  if (type === 'number') return Number.isFinite(Number(value)) ? Number(value) : '';
  if (type === 'percent') return Number.isFinite(Number(value)) ? `${Math.round(Number(value) * 10) / 10}%` : '';
  return String(value);
}

/**
 * Neutralises spreadsheet formulas: a cell starting with = + - @ or a control
 * character is prefixed with an apostrophe so Excel shows it as text.
 */
function safeText(text) {
  const s = String(text);
  return /^[=+\-@\t\r]/.test(s) ? `'${s}` : s;
}

function csvCell(value) {
  if (typeof value === 'number') return String(value);
  const s = safeText(value);
  return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
}

/** CSV with a UTF-8 byte-order mark so Excel reads Filipino names correctly. */
function toCsv(columns, rows) {
  const lines = [columns.map((c) => csvCell(c.label)).join(',')];
  for (const row of rows) lines.push(columns.map((c) => csvCell(displayValue(row[c.key], c.type))).join(','));
  return `﻿${lines.join('\r\n')}\r\n`;
}

/** File name such as milklink-inventory-2026-01-01-to-2026-01-31.csv */
function exportFileName(key, range, format) {
  const d = (x) => displayValue(x, 'date');
  return `milklink-${key}-${d(range.from)}-to-${d(range.to)}.${format}`;
}

function percent(part, whole) {
  return whole > 0 ? (part / whole) * 100 : null;
}

module.exports = {
  REPORTS,
  REPORT_CATEGORIES,
  REPORT_ACTIONS,
  REPORT_ACTION_KEYS,
  LEGACY_REPORT_ACTION_KEYS,
  FORMAT_ACTIONS,
  hasAssignedAccess,
  reportActionsOf,
  reportActionsFor,
  canReportAction,
  assignedReportKeys,
  MAX_ROWS,
  DEFAULT_RANGE_DAYS,
  MAX_RANGE_DAYS,
  canRunReport,
  reportsFor,
  resolveRange,
  displayValue,
  safeText,
  csvCell,
  toCsv,
  exportFileName,
  percent,
};
