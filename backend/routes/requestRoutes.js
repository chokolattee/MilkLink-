const express = require('express');
const c = require('../controllers/requestController');
const { authenticate, requireProfile, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/requestValidators');

const id = validate(idParam, 'params');
const review = requirePermission('requests.manage');
const inventory = requirePermission('inventory.manage');
const release = requirePermission('inventory.manage', 'delivery.manage');
const staffView = requirePermission('requests.manage', 'inventory.manage', 'delivery.manage');

const r = express.Router();
r.use(authenticate());
r.get('/mine', requireProfile('recipient'), c.mine);
r.get('/eligibility', requireProfile('recipient'), c.eligibility); // recipient's own checks before Request Donor Milk
r.get('/stock', staffView, c.stock);
r.get('/couriers', release, c.couriers);
// Recipients create their own requests; staff with requests.manage may file one for a recipient.
r.post('/', validate(v.createRequest), c.create);
r.get('/', staffView, validate(v.listRequests, 'query'), c.list);
r.get('/:id', id, c.get); // service checks owner or staff
r.get('/:id/validation', id, review, c.validation);
r.patch('/:id', id, validate(v.updateRequest), c.update); // owner resubmits after correction
r.post('/:id/documents', id, handleUpload(upload.single('file')), c.attachDocument);
r.post('/:id/review', id, review, validate(v.review), c.review);
r.post('/:id/recheck', id, review, c.recheck);
r.get('/:id/allocation-suggestion', id, inventory, c.suggestion);
r.post('/:id/allocate', id, inventory, validate(v.allocate), c.allocate);
r.post('/:id/deallocate', id, inventory, validate(v.reason), c.deallocate);
r.post('/:id/prepare', id, inventory, c.prepare);
r.post('/:id/dispense', id, release, validate(v.dispense), c.dispense);
r.post('/:id/complete', id, release, validate(v.complete), c.complete);
r.post('/:id/cancel', id, validate(v.reason), c.cancel); // owner or staff

module.exports = r;
