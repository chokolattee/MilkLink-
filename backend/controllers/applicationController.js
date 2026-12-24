const donorService = require('../services/donorService');
const recipientService = require('../services/recipientService');
const common = require('../services/applicationCommon');
const ApiError = require('../utils/ApiError');
const { ok, created } = require('../utils/response');
const { parsePagination } = require('../utils/query');
const { hasForbiddenKey } = require('../middleware/sanitize');
const { formatIssues } = require('../middleware/validate');
const { uuid } = require('../validators/common');
const schemas = require('../validators/applicationValidators');

const SERVICES = { donor: donorService, recipient: recipientService };
const SCHEMAS = { donor: schemas.donorApplication, recipient: schemas.recipientApplication };

function submit(kind) {
  return async (req, res) => {
    const key = req.get('idempotency-key');
    if (!uuid.safeParse(key).success) {
      throw ApiError.badRequest('Send a UUID Idempotency-Key header so retries cannot create duplicates');
    }
    let raw;
    try {
      raw = JSON.parse(req.body && req.body.data);
    } catch {
      throw ApiError.badRequest('Field "data" must contain the application as JSON');
    }
    if (hasForbiddenKey(raw)) throw ApiError.badRequest('Request contains forbidden keys');
    const parsed = SCHEMAS[kind].safeParse(raw);
    if (!parsed.success) throw ApiError.badRequest('Validation failed', formatIssues(parsed.error));

    const result = await SERVICES[kind].submitApplication({ input: parsed.data, files: req.files || {}, submissionKey: key.toLowerCase() });
    created(res, result);
  };
}

function list(kind) {
  return async (req, res) => {
    const { items, meta } = await SERVICES[kind].listApplications(req.valid.query, parsePagination(req.valid.query));
    ok(res, items, meta);
  };
}

function getOne(kind) {
  return async (req, res) => ok(res, await SERVICES[kind].getApplicationForUser(req, req.params.id));
}

function mine(kind) {
  return async (req, res) => ok(res, await SERVICES[kind].myApplications(req.user));
}

function review(kind) {
  return async (req, res) => ok(res, await SERVICES[kind].reviewApplication(req, req.params.id, req.valid.body));
}

function pdf(kind) {
  return async (req, res) => {
    const app = await SERVICES[kind].getApplicationForUser(req, req.params.id);
    ok(res, await common.pdfLink(req, kind, app, { download: req.query.download === 'true' }));
  };
}

function retryPdf(kind) {
  return async (req, res) => {
    const app = await SERVICES[kind].getApplicationForUser(req, req.params.id);
    ok(res, await common.retryPdf(kind, app));
  };
}

async function addScreening(req, res) {
  created(res, await donorService.addScreeningResult(req, req.params.id, req.valid.body));
}

async function correctScreening(req, res) {
  ok(res, await donorService.correctScreeningResult(req, req.params.id, req.params.resultId, req.valid.body));
}

async function uploadLabDocument(req, res) {
  created(res, await donorService.uploadLabDocument(req, req.params.id, req.file));
}

async function uploadRequirement(req, res) {
  created(res, await recipientService.uploadRequirement(req, req.params.id, req.params.type, req.file));
}

async function verifyRequirement(req, res) {
  ok(res, await recipientService.verifyRequirement(req, req.params.id, req.params.type, req.valid.body));
}

module.exports = { submit, list, getOne, mine, review, pdf, retryPdf, addScreening, correctScreening, uploadLabDocument, uploadRequirement, verifyRequirement };
