const express = require('express');
const c = require('../controllers/siteController');
const { authenticate, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { siteUpdate } = require('../validators/siteValidators');

const router = express.Router();
router.get('/', c.getPublic);
// System Settings module (admin accounts only; SuperAdmin always passes).
router.get('/admin', authenticate(), requirePermission('site-settings:view'), c.getAdmin);
router.put('/', authenticate(), requirePermission('site-settings:edit'), validate(siteUpdate), c.update);

module.exports = router;
