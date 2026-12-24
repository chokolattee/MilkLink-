// Phase 5: schedules, donations (the inventory unit), Stage A-D inventory, storage units, batches.
const schedules = require('../services/scheduleService');
const donations = require('../services/donationService');
const inventory = require('../services/inventoryService');
const units = require('../services/storageUnitService');
const batches = require('../services/batchService');
const batchQr = require('../services/batchQrService');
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
  async getSchedule(req, res) {
    ok(res, await schedules.get(req, req.params.id));
  },
  async personnel(req, res) {
    ok(res, await schedules.personnel(req, req.valid.query));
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
    ok(res, await schedules.assign(req, req.params.id, req.valid.body));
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
    ok(res, await donations.get(req, req.params.id));
  },
  async correctDonationVolume(req, res) {
    ok(res, await donations.correctVolume(req, req.params.id, req.valid.body));
  },
  async donationQr(req, res) {
    ok(res, await batchQr.getForDonation(req, req.params.id));
  },
  async resolveDonationQr(req, res) {
    ok(res, await batchQr.resolveDonation(req, req.valid.body.payload));
  },
  async attachWaiver(req, res) {
    created(res, await donations.attachWaiver(req, req.params.id, req.file));
  },

  // Inventory
  async listInventory(req, res) {
    const { items, meta } = await inventory.list(req, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async inventoryStages(req, res) {
    ok(res, await inventory.stages(req));
  },
  async getInventory(req, res) {
    ok(res, await inventory.get(req, req.params.id));
  },
  async discardInventory(req, res) {
    ok(res, await inventory.discard(req, req.params.id, req.valid.body));
  },

  // Batches
  async eligibleDonations(req, res) {
    ok(res, await batches.eligibleDonations(req, req.valid.query));
  },
  async listBatches(req, res) {
    const { items, meta } = await batches.list(req, req.valid.query, page(req));
    ok(res, items, meta);
  },
  async getBatch(req, res) {
    ok(res, await batches.get(req, req.params.id));
  },
  async batchQr(req, res) {
    ok(res, await batchQr.getForBatch(req, req.params.id));
  },
  async resolveBatchQr(req, res) {
    ok(res, await batchQr.resolve(req, req.valid.body.payload));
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
