// Staff and administrator account management (User Management module).
// SuperAdmin always passes; Admin accounts need the assigned action. The
// service also enforces the role hierarchy (no self edits, Admin accounts only
// by SuperAdmin, SuperAdmin never edited here).
const express = require('express');
const c = require('../controllers/accountController');
const { authenticate, requireRole, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const v = require('../validators/authValidators');
const { idParam } = require('../validators/applicationValidators');

const id = validate(idParam, 'params');
const can = (action) => requirePermission(`users:${action}`);

const router = express.Router();
// Staff accounts can never manage accounts, whatever they hold.
router.use(authenticate(), requireRole('Admin', 'SuperAdmin'));

router.get('/', can('view'), validate(v.listUsers, 'query'), c.listUsers);
router.get('/permission-catalog', can('view'), c.permissionCatalog);
// Report Access Management: SuperAdmin only, whatever an Admin holds.
const superOnly = requireRole('SuperAdmin');
router.get('/report-access', superOnly, validate(v.listUsers, 'query'), c.reportAccessList);
router.get('/report-access/catalog', superOnly, c.reportAccessCatalog);
router.put('/:id/report-access', id, superOnly, validate(v.userReportAccess), c.setReportAccess);
router.post('/', can('create'), validate(v.createUser), c.createUser);
router.get('/:id', id, can('view'), c.getUser);
router.patch('/:id', id, can('edit'), validate(v.updateUser), c.updateUser);
router.put('/:id/permissions', id, can('assign'), validate(v.userPermissions), c.setPermissions);
router.patch('/:id/status', id, can('manage'), validate(v.userStatus), c.setStatus);
router.post('/:id/reset-password', id, can('manage'), c.resetPassword);

module.exports = router;
