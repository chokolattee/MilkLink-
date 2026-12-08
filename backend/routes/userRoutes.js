// Staff and administrator account management (Admin and SuperAdmin only).
const express = require('express');
const c = require('../controllers/accountController');
const { authenticate, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const v = require('../validators/authValidators');
const { idParam } = require('../validators/applicationValidators');

const router = express.Router();
router.use(authenticate(), requireRole('Admin', 'SuperAdmin'));

router.get('/', validate(v.listUsers, 'query'), c.listUsers);
router.post('/', validate(v.createUser), c.createUser);
router.get('/:id', validate(idParam, 'params'), c.getUser);
router.patch('/:id', validate(idParam, 'params'), validate(v.updateUser), c.updateUser);
router.patch('/:id/status', validate(idParam, 'params'), validate(v.userStatus), c.setStatus);
router.post('/:id/reset-password', validate(idParam, 'params'), c.resetPassword);

module.exports = router;
