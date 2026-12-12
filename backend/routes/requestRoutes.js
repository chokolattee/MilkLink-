const express = require('express');
const c = require('../controllers/requestController');
const { authenticate, requireProfile, requirePermission, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/requestValidators');

const id = validate(idParam, 'params');
// Reservation, dispensing, hand-over and cancellation are milk bank admin decisions.
const admin = requireRole('Admin', 'SuperAdmin');
const staffView = requirePermission('requests.manage', 'inventory.manage', 'delivery.manage');

const r = express.Router();
r.use(authenticate());
r.get('/mine', requireProfile('recipient'), c.mine);
r.get('/eligibility', requireProfile('recipient'), c.eligibility); // recipient's own checks before Request Donor Milk
r.get('/stock', staffView, c.stock);
// Registered recipients submit their own requests; staff with requests.manage may file one for a registered recipient.
r.post('/', validate(v.createRequest), c.create);
r.get('/', staffView, validate(v.listRequests, 'query'), c.list);
r.get('/:id', id, c.get); // service checks owner or staff
r.get('/:id/review', id, staffView, c.review);
r.post('/:id/documents', id, handleUpload(upload.single('file')), c.attachDocument);
r.get('/:id/availability', id, admin, c.availability);
r.post('/:id/reserve', id, admin, validate(v.reserve), c.reserve);
r.post('/:id/dispense', id, admin, validate(v.dispense), c.dispense);
r.post('/:id/handover', id, admin, handleUpload(upload.single('signature')), validate(v.handover), c.handover);
r.post('/:id/cancel', id, admin, validate(v.reason), c.cancel);

module.exports = r;
