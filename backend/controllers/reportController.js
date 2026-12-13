// Phase 10: reports and exports.
// Report access: which reports an account may open comes from
// reportRules.canRunReport; which actions it may use (view, generate, filter,
// export-pdf, export-excel, save, saved-view, saved-delete) from
// reportRules.reportActionsOf. Every endpoint checks both here, not only the apps.
const reports = require('../services/reportService');
const exporter = require('../services/reportExport');
const audit = require('../services/auditService');
const { User, SavedReport } = require('../models');
const ApiError = require('../utils/ApiError');
const { ok, created } = require('../utils/response');
const { reportsFor, reportActionsOf, canReportAction, FORMAT_ACTIONS, REPORTS } = require('../utils/reportRules');
const { needsActivation } = require('../utils/permissions');

const PERIOD = ['from', 'to'];

function requireAction(user, action, message) {
  if (!canReportAction(user, action)) throw ApiError.forbidden(message);
}

/** Without the filter action only the report period may be set. */
function checkFilters(user, filters) {
  const extra = Object.keys(filters).filter((k) => !PERIOD.includes(k) && filters[k] != null && filters[k] !== '');
  if (extra.length && !canReportAction(user, 'filter')) {
    throw ApiError.forbidden('You do not have permission to apply report filters');
  }
}

function checkFormat(user, format) {
  requireAction(user, FORMAT_ACTIONS[format], `You do not have permission to export ${format === 'pdf' ? 'PDF' : 'Excel or CSV'} files`);
  if (format === 'xlsx' && !exporter.excelAvailable()) {
    throw new ApiError(501, 'NOT_CONFIGURED', 'Excel export is not available on this server. Use CSV instead.');
  }
}

/**
 * A short-lived, single-use download link for a report the user may still run.
 * The URL holds only an opaque code: no account id, filters or signed token.
 */
function linkFor(user, key, format, filters) {
  const code = exporter.issueDownloadCode(user, key, format, filters);
  return { path: `/reports/download?token=${encodeURIComponent(code)}`, expiresInSeconds: exporter.LINK_TTL_SECONDS };
}

/** The caller's own saved report, or 404 (never reveals other accounts' reports). */
async function ownSaved(user, id) {
  const saved = await SavedReport.findOne({ _id: id, owner: user._id });
  if (!saved) throw ApiError.notFound('Saved report not found');
  return saved;
}

module.exports = {
  async list(req, res) {
    const list = reportsFor(req.user).map((r) => ({ ...r, statuses: reports.STATUS_SETS[r.key] || [] }));
    const actions = reportActionsOf(req.user);
    const formats = Object.keys(exporter.FORMATS).filter((f) => actions.includes(FORMAT_ACTIONS[f]));
    ok(res, { reports: list, actions, excel: exporter.excelAvailable(), formats });
  },

  async run(req, res) {
    requireAction(req.user, 'generate', 'You do not have permission to generate reports');
    checkFilters(req.user, req.valid.query);
    const report = await reports.run(req.user, req.valid.params.key, req.valid.query);
    await audit.log({
      req,
      action: 'report.generated',
      entityType: 'Report',
      details: { report: report.key, filters: report.filters, rows: report.rows.length },
    });
    ok(res, report);
  },

  /** Checks access now and returns a short-lived download link. */
  async exportLink(req, res) {
    const { format, ...filters } = req.valid.body;
    const key = req.valid.params.key;
    checkFormat(req.user, format);
    checkFilters(req.user, filters);
    // Run once so an invalid filter or missing permission fails here, not in the browser tab.
    await reports.run(req.user, key, filters);
    ok(res, linkFor(req.user, key, format, filters));
  },

  /** Opened directly by the browser. Re-checks the account and permission before sending the file. */
  async download(req, res) {
    const payload = exporter.redeemDownloadCode(req.valid.query.token);
    const user = await User.findById(payload.sub).select('+tokenVersion');
    if (!user || user.tokenVersion !== payload.tv || ['Deactivated', 'Archived'].includes(user.accountStatus) || needsActivation(user)) {
      throw ApiError.unauthenticated('This download link is no longer valid. Sign in and export the report again.');
    }
    req.user = user;
    // Access may have changed since the link was issued.
    checkFormat(user, payload.format);
    checkFilters(user, payload.filters || {});
    const report = await reports.run(user, payload.key, payload.filters || {});
    const file = await exporter.render(report, payload.format);
    await audit.log({
      req,
      action: 'report.exported',
      entityType: 'Report',
      details: { report: payload.key, format: payload.format, filters: report.filters, rows: report.rows.length },
    });
    res.set({
      'Content-Type': file.contentType,
      'Content-Disposition': `attachment; filename="${file.fileName}"`,
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    res.send(file.body);
  },

  // ---------- saved reports (own only) ----------

  async save(req, res) {
    const { format, ...filters } = req.valid.body;
    const key = req.valid.params.key;
    requireAction(req.user, 'save', 'You do not have permission to save reports');
    checkFormat(req.user, format);
    checkFilters(req.user, filters);
    const report = await reports.run(req.user, key, filters);
    const def = REPORTS.find((r) => r.key === key);
    const saved = await SavedReport.create({
      owner: req.user._id,
      key,
      title: report.title,
      category: def.category,
      filters,
      format,
      rangeFrom: report.range.from,
      rangeTo: report.range.to,
      rows: report.rows.length,
      generatedAt: report.generatedAt,
    });
    await audit.log({ req, action: 'report.saved', entityType: 'SavedReport', entityId: saved._id, details: { report: key, format, filters: report.filters } });
    created(res, saved);
  },

  async savedList(req, res) {
    requireAction(req.user, 'saved-view', 'You do not have permission to view saved reports');
    const items = await SavedReport.find({ owner: req.user._id }).sort({ createdAt: -1 }).limit(200);
    ok(res, items);
  },

  /** Rebuilds the saved report's file from live records via a fresh download link. */
  async savedExport(req, res) {
    requireAction(req.user, 'saved-view', 'You do not have permission to view saved reports');
    const saved = await ownSaved(req.user, req.valid.params.id);
    checkFormat(req.user, saved.format);
    checkFilters(req.user, saved.filters || {});
    await reports.run(req.user, saved.key, saved.filters || {});
    ok(res, linkFor(req.user, saved.key, saved.format, saved.filters || {}));
  },

  async savedRemove(req, res) {
    requireAction(req.user, 'saved-delete', 'You do not have permission to delete saved reports');
    const saved = await ownSaved(req.user, req.valid.params.id);
    await saved.deleteOne();
    await audit.log({ req, action: 'report.saved_deleted', entityType: 'SavedReport', entityId: saved._id, details: { report: saved.key, format: saved.format } });
    ok(res, { deleted: true });
  },
};
