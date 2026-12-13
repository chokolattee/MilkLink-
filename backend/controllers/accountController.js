const accountService = require('../services/accountService');
const ApiError = require('../utils/ApiError');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');

module.exports = {
  async getProfile(req, res) {
    ok(res, await accountService.getProfile(req.user._id));
  },
  async removeProfileImage(req, res) {
    ok(res, await accountService.removeProfileImage(req));
  },
  async updateMe(req, res) {
    ok(res, await accountService.updateMe(req, req.valid.body));
  },
  async uploadProfileImage(req, res) {
    if (!req.file) throw ApiError.badRequest('Attach an image in the "file" field');
    created(res, await accountService.setProfileImage(req, req.file));
  },
  async createUser(req, res) {
    created(res, await accountService.createStaffUser(req, req.valid.body));
  },
  async listUsers(req, res) {
    const { items, meta } = await accountService.listUsers(req.valid.query, parsePagination(req.valid.query));
    ok(res, items, meta);
  },
  async getUser(req, res) {
    ok(res, await accountService.getUser(req.params.id));
  },
  async updateUser(req, res) {
    ok(res, await accountService.updateUser(req, req.params.id, req.valid.body));
  },
  async setPermissions(req, res) {
    ok(res, await accountService.setPermissions(req, req.params.id, req.valid.body.permissions));
  },
  async permissionCatalog(req, res) {
    ok(res, accountService.permissionCatalog(req.user));
  },
  async reportAccessList(req, res) {
    const { items, meta } = await accountService.reportAccessList(req.valid.query, parsePagination(req.valid.query));
    ok(res, items, meta);
  },
  async reportAccessCatalog(req, res) {
    ok(res, accountService.reportAccessCatalog());
  },
  async setReportAccess(req, res) {
    ok(res, await accountService.setReportAccess(req, req.params.id, req.valid.body));
  },
  async setStatus(req, res) {
    ok(res, await accountService.setUserStatus(req, req.params.id, req.valid.body.status));
  },
  async resetPassword(req, res) {
    ok(res, await accountService.resetPassword(req, req.params.id));
  },
};
