const express = require('express');
const c = require('../controllers/siteController');
const { authenticate, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { siteUpdate } = require('../validators/siteValidators');

const router = express.Router();
router.get('/', c.getPublic);
router.get('/admin', authenticate(), requireRole('Admin', 'SuperAdmin'), c.getAdmin);
router.put('/', authenticate(), requireRole('Admin', 'SuperAdmin'), validate(siteUpdate), c.update);

module.exports = router;
