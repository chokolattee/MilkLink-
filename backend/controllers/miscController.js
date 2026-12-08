// Files, notifications and audit logs.
const documentService = require('../services/documentService');
const notificationService = require('../services/notificationService');
const pushService = require('../services/pushService');
const auditService = require('../services/auditService');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');

module.exports = {
  async uploadFile(req, res) {
    created(res, await documentService.uploadDocument(req, req.valid.body, req.file));
  },
  async getFile(req, res) {
    ok(res, await documentService.getFileMeta(req, req.params.id));
  },
  async fileAccess(req, res) {
    ok(res, await documentService.getAccessLink(req, req.params.id, { download: req.query.download === 'true' }));
  },
  async deleteFile(req, res) {
    ok(res, await documentService.removeFile(req, req.params.id));
  },

  async listNotifications(req, res) {
    const q = req.valid.query;
    const { items, meta } = await notificationService.listForUser(req.user._id, { unreadOnly: q.unreadOnly === 'true' }, parsePagination(q));
    ok(res, items, meta);
  },
  async markRead(req, res) {
    ok(res, await notificationService.markRead(req.user._id, req.params.id));
  },
  async markAllRead(req, res) {
    ok(res, await notificationService.markAllRead(req.user._id));
  },
  async registerDevice(req, res) {
    ok(res, await pushService.registerDevice(req.user._id, req.valid.body));
  },
  async unregisterDevice(req, res) {
    ok(res, await pushService.unregisterDevice(req.user._id, req.valid.body.token));
  },
  async channels(req, res) {
    ok(res, { push: pushService.enabled(), email: Boolean(require('../config/env').smtp.host) });
  },

  async listAudit(req, res) {
    const q = req.valid.query;
    const { items, meta } = await auditService.list(q, parsePagination(q));
    ok(res, items, meta);
  },
};
