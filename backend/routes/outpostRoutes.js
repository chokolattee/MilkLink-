const express = require('express');
const service = require('../services/outpostService');
const { authenticate, requireRole } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { z, trimmed } = require('../validators/common');
const { idParam } = require('../validators/applicationValidators');
const { ok, created } = require('../utils/response');

const optText = (max) => z.string().trim().max(max).optional();
const DAYS = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const fields = {
  name: trimmed(100),
  barangay: optText(100),
  address: optText(300),
  contactPerson: optText(150),
  contactNumber: optText(20),
  operatingDays: z.array(z.enum(DAYS)).max(7).optional(),
  operatingHours: optText(60),
  assignedPersonnel: z.array(z.string().regex(/^[a-f\d]{24}$/i, 'Invalid id')).max(20).optional(),
  isSample: z.boolean().optional(),
  active: z.boolean().optional(),
  notes: optText(500),
};
const createOutpost = z.object(fields);
const updateOutpost = z.object(fields).partial();
const listQuery = z.object({ active: z.enum(['all', 'true']).optional(), withStats: z.enum(['true', 'false']).optional() });

const admin = requireRole('Admin', 'SuperAdmin');
const router = express.Router();
router.use(authenticate());

// Any signed-in user (donors on the Donate Milk page) sees where milk is collected:
// active outposts with their public details only, never notes or contact persons.
// isSample tells the page to label unverified demo records.
router.get('/locations', async (req, res) => {
  const outposts = await service.list({});
  ok(
    res,
    outposts.map((o) => ({
      _id: o._id,
      id: o.id,
      name: o.name,
      barangay: o.barangay || null,
      address: o.address || null,
      contactNumber: o.contactNumber || null,
      operatingDays: o.operatingDays || [],
      operatingHours: o.operatingHours || null,
      isSample: o.isSample === true,
    }))
  );
});

// Admins load clearly labelled demo collection posts once; existing names are skipped.
router.post('/samples', admin, async (req, res) => created(res, await service.createSamples(req)));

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
