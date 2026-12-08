const express = require('express');
const service = require('../services/outpostService');
const { authenticate, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { z, trimmed } = require('../validators/common');
const { idParam } = require('../validators/applicationValidators');
const { ok, created } = require('../utils/response');

const optText = (max) => z.string().trim().max(max).optional();
const fields = {
  name: trimmed(100),
  address: optText(300),
  contactPerson: optText(150),
  contactNumber: optText(20),
  active: z.boolean().optional(),
  notes: optText(500),
};
const createOutpost = z.object(fields);
const updateOutpost = z.object(fields).partial();
const listQuery = z.object({ active: z.enum(['all', 'true']).optional(), withStats: z.enum(['true', 'false']).optional() });

const admin = requireRole('Admin', 'SuperAdmin');
const router = express.Router();
router.use(authenticate());

// Staff read the active list (pickers); only admins see inactive outposts and totals.
router.get('/', requireRole('Staff', 'Admin', 'SuperAdmin'), validate(listQuery, 'query'), async (req, res) => {
  const q = { ...req.valid.query };
  if (!['Admin', 'SuperAdmin'].includes(req.user.role)) {
    delete q.active;
    delete q.withStats;
  }
  ok(res, await service.list(q));
});
router.post('/', admin, validate(createOutpost), async (req, res) => created(res, await service.create(req, req.valid.body)));
router.patch('/:id', validate(idParam, 'params'), admin, validate(updateOutpost), async (req, res) =>
  ok(res, await service.update(req, req.params.id, req.valid.body))
);

module.exports = router;
