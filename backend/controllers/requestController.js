// Phase 7: milk requests and distribution.
const s = require('../services/requestService');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');

module.exports = {
  async create(req, res) {
    const key = req.get('Idempotency-Key');
    const { request, replayed } = await s.create(req, req.valid.body, key ? key.slice(0, 100) : null);
    (replayed ? ok : created)(res, request);
  },
  async list(req, res) {
    const { items, meta } = await s.list(req, req.valid.query, parsePagination(req.valid.query));
    ok(res, items, meta);
  },
  async mine(req, res) {
    ok(res, await s.mine(req.user));
  },
  async stock(req, res) {
    ok(res, await s.stock());
  },
  async eligibility(req, res) {
    ok(res, await s.eligibility(req.user));
  },
  async couriers(req, res) {
    ok(res, await s.couriers());
  },
  async get(req, res) {
    ok(res, await s.get(req, req.params.id));
  },
  async validation(req, res) {
    ok(res, await s.validation(req, req.params.id));
  },
  async update(req, res) {
    ok(res, await s.update(req, req.params.id, req.valid.body));
  },
  async attachDocument(req, res) {
    created(res, await s.attachDocument(req, req.params.id, req.body && req.body.kind, req.file));
  },
  async review(req, res) {
    ok(res, await s.review(req, req.params.id, req.valid.body));
  },
  async recheck(req, res) {
    ok(res, await s.recheck(req, req.params.id));
  },
  async suggestion(req, res) {
    ok(res, await s.suggestion(req, req.params.id));
  },
  async allocate(req, res) {
    ok(res, await s.allocate(req, req.params.id, req.valid.body));
  },
  async deallocate(req, res) {
    ok(res, await s.deallocate(req, req.params.id, req.valid.body.reason));
  },
  async prepare(req, res) {
    ok(res, await s.prepare(req, req.params.id));
  },
  async dispense(req, res) {
    ok(res, await s.dispense(req, req.params.id, req.valid.body));
  },
  async complete(req, res) {
    ok(res, await s.complete(req, req.params.id, req.valid.body));
  },
  async cancel(req, res) {
    ok(res, await s.cancel(req, req.params.id, req.valid.body.reason));
  },
};
