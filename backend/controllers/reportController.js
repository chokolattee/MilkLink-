// Phase 10: reports and exports.
// Report access and every report action are checked here, not only in the apps.
const reports = require('../services/reportService');
const exporter = require('../services/reportExport');
const audit = require('../services/auditService');
const { User, SavedReport } = require('../models');
const ApiError = require('../utils/ApiError');
const { ok, created } = require('../utils/response');
const { reportsFor, reportActionsOf, canReportAction, canRunReport, FORMAT_ACTIONS, REPORTS } = require('../utils/reportRules');
const { needsActivation } = require('../utils/permissions');

function requireAction(user, action, key, message) {
  if (!canReportAction(user, action, key)) throw ApiError.forbidden(message);
}

function requireReportView(user, key) {
  if (!canRunReport(user, key) || !canReportAction(user, 'view', key)) {
    throw ApiError.forbidden('You do not have permission to view this report');
  }
}

function checkFormat(user, key, format) {
  const label = { pdf: 'PDF', xlsx: 'Excel', csv: 'CSV' }[format] || format;
  requireAction(user, FORMAT_ACTIONS[format], key, `You do not have permission to export ${label} files`);
  if (format === 'xlsx' && !exporter.excelAvailable()) {
    throw new ApiError(501, 'NOT_CONFIGURED', 'Excel export is not available on this server. Use CSV instead.');
  }
}

/** A short-lived, single-use link. Its URL contains no account id or filters. */
function linkFor(user, key, format, filters, purpose = 'export') {
  const code = exporter.issueDownloadCode(user, key, format, filters, purpose);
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
    const key = req.valid.params.key;
    requireReportView(req.user, key);
    requireAction(req.user, 'generate', key, 'You do not have permission to generate this report');
    const report = await reports.run(req.user, key, req.valid.query);
    await audit.log({
      req,
      action: 'report.generated',
      entityType: 'Report',
      details: { report: report.key, filters: report.filters, rows: report.rows.length },
    });
    ok(res, report);
  },

  async exportLink(req, res) {
    const { format, ...filters } = req.valid.body;
    const key = req.valid.params.key;
    requireReportView(req.user, key);
    requireAction(req.user, 'generate', key, 'You do not have permission to generate this report');
    checkFormat(req.user, key, format);
    await reports.run(req.user, key, filters);
    ok(res, linkFor(req.user, key, format, filters));
  },

  async printLink(req, res) {
    const key = req.valid.params.key;
    const filters = req.valid.body;
    requireReportView(req.user, key);
    requireAction(req.user, 'generate', key, 'You do not have permission to generate this report');
    requireAction(req.user, 'print', key, 'You do not have permission to print this report');
    await reports.run(req.user, key, filters);
    ok(res, linkFor(req.user, key, 'pdf', filters, 'print'));
  },

  /** Re-checks current access before sending the signed report document. */
  async download(req, res) {
    const payload = exporter.redeemDownloadCode(req.valid.query.token);
    const user = await User.findById(payload.sub).select('+tokenVersion');
    if (!user || user.tokenVersion !== payload.tv || ['Deactivated', 'Archived'].includes(user.accountStatus) || needsActivation(user)) {
      throw ApiError.unauthenticated('This download link is no longer valid. Sign in and export the report again.');
    }
    req.user = user;
    requireReportView(user, payload.key);
    requireAction(user, 'generate', payload.key, 'You do not have permission to generate this report');
    const printing = payload.purpose === 'print';
    if (printing) {
      if (payload.format !== 'pdf') throw ApiError.unauthenticated('This print link is invalid.');
      requireAction(user, 'print', payload.key, 'You do not have permission to print this report');
    } else {
      checkFormat(user, payload.key, payload.format);
    }
    const report = await reports.run(user, payload.key, payload.filters || {});
    const file = await exporter.render(report, payload.format);
    await audit.log({
      req,
      action: printing ? 'report.printed' : 'report.exported',
      entityType: 'Report',
      details: printing
        ? { report: payload.key }
        : { report: payload.key, format: payload.format, filters: report.filters, rows: report.rows.length },
    });
    res.set({
      'Content-Type': file.contentType,
      'Content-Disposition': `${printing ? 'inline' : 'attachment'}; filename="${file.fileName}"`,
      'Cache-Control': 'no-store',
      'X-Content-Type-Options': 'nosniff',
    });
    res.send(file.body);
  },

  async save(req, res) {
    const { format, ...filters } = req.valid.body;
    const key = req.valid.params.key;
    requireReportView(req.user, key);
    requireAction(req.user, 'generate', key, 'You do not have permission to generate this report');
    requireAction(req.user, 'save', key, 'You do not have permission to save this report');
    const report = await reports.run(req.user, key, filters);
    const def = REPORTS.find((r) => r.key === key);
    const saved = await SavedReport.create({
      owner: req.user._id,
      key,
      title: report.title,
      category: def.category,
      filters,
      format: format || 'pdf',
      rangeFrom: report.range.from,
      rangeTo: report.range.to,
      rows: report.rows.length,
      generatedAt: report.generatedAt,
    });
    await audit.log({ req, action: 'report.saved', entityType: 'SavedReport', entityId: saved._id, details: { report: key, filters: report.filters } });
    created(res, saved);
  },

  async savedList(req, res) {
    requireAction(req.user, 'saved-view', null, 'You do not have permission to view saved reports');
    const saved = await SavedReport.find({ owner: req.user._id }).sort({ createdAt: -1 }).limit(200);
    const items = saved
      .filter((item) => canReportAction(req.user, 'view', item.key))
      .map((item) => ({
        ...item.toJSON(),
        canDelete: canReportAction(req.user, 'save', item.key),
        formats: canReportAction(req.user, 'generate', item.key)
          ? Object.keys(exporter.FORMATS).filter((format) =>
              canReportAction(req.user, FORMAT_ACTIONS[format], item.key) && (format !== 'xlsx' || exporter.excelAvailable()))
          : [],
        canPrint: canReportAction(req.user, 'print', item.key) && canReportAction(req.user, 'generate', item.key),
      }));
    ok(res, items);
  },

  async savedExport(req, res) {
    requireAction(req.user, 'saved-view', null, 'You do not have permission to view saved reports');
    const saved = await ownSaved(req.user, req.valid.params.id);
    requireReportView(req.user, saved.key);
    requireAction(req.user, 'generate', saved.key, 'You do not have permission to generate this report');
    checkFormat(req.user, saved.key, saved.format);
    await reports.run(req.user, saved.key, saved.filters || {});
    ok(res, linkFor(req.user, saved.key, saved.format, saved.filters || {}));
  },

  async savedPrint(req, res) {
    requireAction(req.user, 'saved-view', null, 'You do not have permission to view saved reports');
    const saved = await ownSaved(req.user, req.valid.params.id);
    requireReportView(req.user, saved.key);
    requireAction(req.user, 'generate', saved.key, 'You do not have permission to generate this report');
    requireAction(req.user, 'print', saved.key, 'You do not have permission to print this report');
    await reports.run(req.user, saved.key, saved.filters || {});
    ok(res, linkFor(req.user, saved.key, 'pdf', saved.filters || {}, 'print'));
  },

  async savedRemove(req, res) {
    const saved = await ownSaved(req.user, req.valid.params.id);
    requireAction(req.user, 'save', saved.key, 'You do not have permission to delete this saved report');
    await saved.deleteOne();
    await audit.log({ req, action: 'report.saved_deleted', entityType: 'SavedReport', entityId: saved._id, details: { report: saved.key } });
    ok(res, { deleted: true });
  },
};
