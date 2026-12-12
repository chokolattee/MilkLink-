// Phase 8: content and portal dashboards.
const content = require('../services/contentService');
const dashboard = require('../services/dashboardService');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');

const page = (req) => parsePagination(req.valid.query);

module.exports = {
  async dashboard(req, res) {
    ok(res, await dashboard.forUser(req.user));
  },
  // Readers (public visitors get req.user = undefined)
  async list(req, res) {
    const { items, meta } = await content.listVisible(req.valid.params.type, req.user, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async get(req, res) {
    ok(res, await content.getVisible(req.valid.params.type, req.user, req.valid.params.id));
  },
  async facets(req, res) {
    ok(res, await content.facets(req.valid.params.type, req.user));
  },
  async myEvents(req, res) {
    ok(res, await content.myEvents(req.user));
  },
  async register(req, res) {
    ok(res, await content.register(req, req.params.id));
  },
  async unregister(req, res) {
    ok(res, await content.unregister(req, req.params.id));
  },
  // Content managers
  async taxonomy(req, res) {
    ok(res, await content.listTaxonomy(req.valid.params.kind, req.valid.query));
  },
  async createTaxonomy(req, res) {
    created(res, await content.createTaxonomy(req, req.valid.body));
  },
  async adminList(req, res) {
    const { items, meta } = await content.adminList(req.valid.params.type, req.user, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async adminGet(req, res) {
    ok(res, await content.adminGet(req.valid.params.type, req.user, req.valid.params.id));
  },
  async create(req, res) {
    created(res, await content.create(req, req.valid.params.type, req.valid.body));
  },
  async update(req, res) {
    ok(res, await content.update(req, req.valid.params.type, req.valid.params.id, req.valid.body));
  },
  async publish(req, res) {
    ok(res, await content.publish(req, req.valid.params.type, req.valid.params.id));
  },
  async archive(req, res) {
    ok(res, await content.archive(req, req.valid.params.type, req.valid.params.id));
  },
  async cover(req, res) {
    ok(res, await content.setCover(req, req.valid.params.type, req.valid.params.id, req.file));
  },
  async removeCover(req, res) {
    ok(res, await content.removeCover(req, req.valid.params.type, req.valid.params.id));
  },
  async remove(req, res) {
    ok(res, await content.remove(req, req.valid.params.type, req.valid.params.id));
  },
  async addImages(req, res) {
    ok(res, await content.addImages(req, req.valid.params.type, req.valid.params.id, req.files));
  },
  async removeImage(req, res) {
    const { type, id, fileId } = req.valid.params;
    ok(res, await content.removeImage(req, type, id, fileId));
  },
  async attendance(req, res) {
    ok(res, await content.markAttendance(req, req.params.id, req.valid.body));
  },
};
