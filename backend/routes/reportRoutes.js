const express = require('express');
const c = require('../controllers/reportController');
const { authenticate, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const v = require('../validators/reportValidators');

const router = express.Router();

// No Authorization header here: the signed link is the credential (see reportExport.js).
router.get('/download', validate(v.downloadQuery, 'query'), c.download);

// Reports module (reports:view). Which reports an account may open and which
// report actions it may use are checked in the controller (reportRules).
const reportsModule = [authenticate(), requirePermission('reports:view')];
const saved = validate(v.savedIdParam, 'params');
const key = validate(v.keyParam, 'params');

router.get('/', ...reportsModule, c.list);

// Saved reports: always the caller's own.
router.get('/saved', ...reportsModule, c.savedList);
router.post('/saved/:id/export', ...reportsModule, saved, c.savedExport);
router.post('/saved/:id/print', ...reportsModule, saved, c.savedPrint);
router.delete('/saved/:id', ...reportsModule, saved, c.savedRemove);

router.get('/:key', ...reportsModule, key, validate(v.runQuery, 'query'), c.run);
router.post('/:key/export', ...reportsModule, key, validate(v.exportBody), c.exportLink);
router.post('/:key/print', ...reportsModule, key, validate(v.printBody), c.printLink);
router.post('/:key/save', ...reportsModule, key, validate(v.saveBody), c.save);

module.exports = router;
