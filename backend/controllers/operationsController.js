// Phase 5: schedules, donations, raw milk inventory, storage units.
const schedules = require('../services/scheduleService');
const donations = require('../services/donationService');
const inventory = require('../services/inventoryService');
const units = require('../services/storageUnitService');
const batches = require('../services/batchService');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');

const page = (req) => parsePagination(req.valid.query);

module.exports = {
  // Schedules
  async createSchedule(req, res) {
    const key = req.get('Idempotency-Key');
    created(res, await schedules.create(req, req.valid.body, key ? key.slice(0, 100) : null));
  },
  async listSchedules(req, res) {
    const { items, meta } = await schedules.list(req, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async mySchedules(req, res) {
    ok(res, await schedules.mine(req.user));
  },
  async eligibleDonors(req, res) {
    ok(res, await schedules.eligibleDonors(req.valid.query));
  },
  async personnel(req, res) {
    ok(res, await schedules.personnel(req));
  },
  async confirmSchedule(req, res) {
    ok(res, await schedules.confirm(req, req.params.id));
  },
  async rejectSchedule(req, res) {
    ok(res, await schedules.reject(req, req.params.id, req.valid.body.reason));
  },
  async completeSchedule(req, res) {
    ok(res, await schedules.complete(req, req.params.id));
  },
  async assignSchedule(req, res) {
    ok(res, await schedules.assign(req, req.params.id, req.valid.body.personnelId));
  },
  async rescheduleSchedule(req, res) {
    ok(res, await schedules.reschedule(req, req.params.id, req.valid.body));
  },
  async cancelSchedule(req, res) {
    ok(res, await schedules.cancel(req, req.params.id, req.valid.body.reason));
  },
  async missSchedule(req, res) {
    ok(res, await schedules.markMissed(req, req.params.id, req.valid.body.reason));
  },

  // Donations
  async createDonation(req, res) {
    const key = req.get('Idempotency-Key') || null;
    const { donation, replayed } = await donations.create(req, req.valid.body, key ? key.slice(0, 100) : null);
    (replayed ? ok : created)(res, donation);
  },
  async listDonations(req, res) {
    const { items, meta } = await donations.list(req, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async myDonations(req, res) {
    ok(res, await donations.mine(req.user));
  },
  async getDonation(req, res) {
    ok(res, await donations.get(req.params.id));
  },
  async receiveDonation(req, res) {
    ok(res, await donations.receive(req, req.params.id, req.valid.body));
  },
  async setScreening(req, res) {
    ok(res, await donations.setScreening(req, req.params.id, req.valid.body));
  },
  async attachWaiver(req, res) {
    created(res, await donations.attachWaiver(req, req.params.id, req.file));
  },

  // Inventory
  async listInventory(req, res) {
    const { items, meta } = await inventory.list(req, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async inventorySummary(req, res) {
    ok(res, await inventory.summary(req));
  },
  async getInventory(req, res) {
    ok(res, await inventory.get(req, req.params.id));
  },
  async startTransfer(req, res) {
    ok(res, await inventory.startTransfer(req, req.valid.body));
  },
  async confirmTransfer(req, res) {
    ok(res, await inventory.confirmTransfer(req, req.valid.body));
  },
  async cancelTransfer(req, res) {
    ok(res, await inventory.cancelTransfer(req, req.valid.body));
  },

  async expireInventory(req, res) {
    ok(res, await inventory.expireDue(req));
  },

  // Batches
  async eligibleBags(req, res) {
    ok(res, await batches.eligibleBags(req));
  },
  async listBatches(req, res) {
    const { items, meta } = await batches.list(req, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async getBatch(req, res) {
    ok(res, await batches.get(req.params.id));
  },
  async createBatch(req, res) {
    created(res, await batches.create(req, req.valid.body));
  },
  async deleteBatch(req, res) {
    ok(res, await batches.removeDraft(req, req.params.id));
  },
  async startBatch(req, res) {
    ok(res, await batches.advance(req, req.params.id, 'start', 'Started'));
  },
  async preLab(req, res) {
    ok(res, await batches.advance(req, req.params.id, 'pre', req.valid.body.result, req.valid.body));
  },
  async pasteurization(req, res) {
    ok(res, await batches.advance(req, req.params.id, 'pasteurization', req.valid.body.status, req.valid.body));
  },
  async postLab(req, res) {
    ok(res, await batches.advance(req, req.params.id, 'post', req.valid.body.result, req.valid.body));
  },
  async cooling(req, res) {
    ok(res, await batches.advance(req, req.params.id, 'cooling', req.valid.body.status, req.valid.body));
  },
  async approval(req, res) {
    ok(res, await batches.advance(req, req.params.id, 'approval', req.valid.body.decision, req.valid.body));
  },

  // Storage units
  async listUnits(req, res) {
    ok(res, await units.list(req, req.query));
  },
  async createUnit(req, res) {
    created(res, await units.create(req, req.valid.body));
  },
  async updateUnit(req, res) {
    ok(res, await units.update(req, req.params.id, req.valid.body));
  },
};
