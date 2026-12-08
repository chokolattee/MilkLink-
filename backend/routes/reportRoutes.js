const express = require('express');
const c = require('../controllers/reportController');
const { authenticate } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const v = require('../validators/reportValidators');

const router = express.Router();

// No Authorization header here: the signed link is the credential (see reportExport.js).
router.get('/download', validate(v.downloadQuery, 'query'), c.download);

router.get('/', authenticate(), c.list);
router.get('/:key', authenticate(), validate(v.keyParam, 'params'), validate(v.runQuery, 'query'), c.run);
router.post('/:key/export', authenticate(), validate(v.keyParam, 'params'), validate(v.exportBody), c.exportLink);

module.exports = router;
