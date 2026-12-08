// Phase 10: report catalogue, access rules and CSV formatting.
// Pure (no env or database imports) so unit tests can load it directly.
const { isAdmin, hasPermission } = require('./permissions');

const MAX_ROWS = 5000;
const DEFAULT_RANGE_DAYS = 30;
const MAX_RANGE_DAYS = 731;

/**
 * Each report lists the permissions that may run it (admins always may) and
 * the filters it accepts. An empty permission list means admins only.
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
    title: 'Requested vs. Approved vs. Dispensed',
    permissions: ['requests.manage', 'inventory.manage'],
    filters: ['facility', 'recipient'],
  },
  { key: 'staff-activity', title: 'Staff Activity', permissions: [], filters: ['staff'] },
  { key: 'delivery', title: 'Delivery', permissions: ['delivery.manage', 'requests.manage'], filters: ['facility', 'staff', 'status'] },
];

const byKey = Object.fromEntries(REPORTS.map((r) => [r.key, r]));

function canRunReport(user, key) {
  const def = byKey[key];
  if (!def || !user) return false;
  if (isAdmin(user)) return true;
  return def.permissions.length > 0 && hasPermission(user, ...def.permissions);
}

function reportsFor(user) {
  return REPORTS.filter((r) => canRunReport(user, r.key)).map(({ key, title, filters }) => ({ key, title, filters }));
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
