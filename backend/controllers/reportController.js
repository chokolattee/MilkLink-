// Phase 10: reports and exports.
const reports = require('../services/reportService');
const exporter = require('../services/reportExport');
const audit = require('../services/auditService');
const { User } = require('../models');
const ApiError = require('../utils/ApiError');
const { ok } = require('../utils/response');
const { reportsFor } = require('../utils/reportRules');
const { needsActivation } = require('../utils/permissions');

module.exports = {
  async list(req, res) {
    const list = reportsFor(req.user).map((r) => ({ ...r, statuses: reports.STATUS_SETS[r.key] || [] }));
    ok(res, { reports: list, excel: exporter.excelAvailable(), formats: Object.keys(exporter.FORMATS) });
  },

  async run(req, res) {
    const report = await reports.run(req.user, req.valid.params.key, req.valid.query);
    ok(res, report);
  },

  /** Checks access now and returns a short-lived download link. */
  async exportLink(req, res) {
    const { format, ...filters } = req.valid.body;
    const key = req.valid.params.key;
    // Run once so an invalid filter or missing permission fails here, not in the browser tab.
    await reports.run(req.user, key, filters);
    if (format === 'xlsx' && !exporter.excelAvailable()) {
      throw new ApiError(501, 'NOT_CONFIGURED', 'Excel export is not available on this server. Use CSV instead.');
    }
    const token = exporter.signExportToken(req.user, key, format, filters);
    ok(res, { path: `/reports/download?token=${encodeURIComponent(token)}`, expiresInSeconds: exporter.LINK_TTL_SECONDS });
  },

  /** Opened directly by the browser. Re-checks the account and permission before sending the file. */
  async download(req, res) {
    const payload = exporter.verifyExportToken(req.valid.query.token);
    const user = await User.findById(payload.sub).select('+tokenVersion');
    if (!user || user.tokenVersion !== payload.tv || ['Deactivated', 'Archived'].includes(user.accountStatus) || needsActivation(user)) {
      throw ApiError.unauthenticated('This download link is no longer valid. Sign in and export the report again.');
    }
    req.user = user;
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
};
