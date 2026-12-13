const express = require('express');
const c = require('../controllers/requestController');
const { authenticate, requireProfile, requirePermission, requireStaffPermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { idParam } = require('../validators/applicationValidators');
const v = require('../validators/requestValidators');

const id = validate(idParam, 'params');
// Reservation, dispensing and hand-over need Dispensing actions; cancellation
// needs requests:reject. Listing needs view on any distribution module.
const staffView = requirePermission('requests:view', 'dispensing:view', 'request-history:view');

const r = express.Router();
r.use(authenticate());
r.get('/mine', requireProfile('recipient'), c.mine);
r.get('/eligibility', requireProfile('recipient'), c.eligibility); // recipient's own checks before Request Donor Milk
r.get('/stock', requirePermission('requests:view', 'dispensing:view'), c.stock);
// Registered recipients submit their own requests; staff need requests:create to file one for a registered recipient.
r.post('/', requireStaffPermission('requests:create'), validate(v.createRequest), c.create);
r.get('/', staffView, validate(v.listRequests, 'query'), c.list);
r.get('/:id', id, c.get); // service checks owner or staff
r.get('/:id/review', id, requirePermission('requests:review', 'dispensing:view'), c.review);
r.post('/:id/documents', id, requireStaffPermission('requests:create', 'requests:review'), handleUpload(upload.single('file')), c.attachDocument);
r.get('/:id/availability', id, requirePermission('dispensing:assign'), c.availability);
r.post('/:id/reserve', id, requirePermission('dispensing:assign'), validate(v.reserve), c.reserve);
r.post('/:id/dispense', id, requirePermission('dispensing:edit'), validate(v.dispense), c.dispense);
r.post('/:id/handover', id, requirePermission('dispensing:edit'), handleUpload(upload.single('signature')), validate(v.handover), c.handover);
r.post('/:id/cancel', id, requirePermission('requests:reject'), validate(v.reason), c.cancel);

module.exports = r;
