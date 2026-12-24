// Profile QR codes: owners read their own (permanent) code; permitted staff resolve scans.
const express = require('express');
const { z } = require('zod');
const qr = require('../services/qrService');
const { ok } = require('../utils/response');
const { authenticate, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');

const router = express.Router();
router.use(authenticate());

router.get('/me', async (req, res) => ok(res, await qr.getMine(req.user)));
// QR codes are permanent: replacing one is always rejected (409 QR_PERMANENT).
router.post('/me/regenerate', async (req) => qr.rejectRegenerate(req));

// Staff view of a donor's ID card: permanent QR code and the masked face.
const { idParam } = require('../validators/applicationValidators');
router.get('/donors/:id', requirePermission('donors:view'), validate(idParam, 'params'), async (req, res) => {
  ok(res, await qr.getForDonor(req, req.valid.params.id));
});
// "View Personal Information": explicit, audited POST so details never appear
// in a URL or browser history. donors:view is re-checked in the service.
router.post('/donors/:id/personal-info', requirePermission('donors:view'), validate(idParam, 'params'), async (req, res) => {
  res.set('Cache-Control', 'no-store');
  ok(res, await qr.personalInfo(req, req.valid.params.id));
});
// Staff view of a recipient's permanent QR code on the recipient profile.
router.get('/recipients/:id', requirePermission('recipients:view'), validate(idParam, 'params'), async (req, res) => {
  ok(res, await qr.getForRecipient(req, req.valid.params.id));
});

// Staff who may view donor or recipient profiles. The service re-checks the
// permission for the kind of profile the code belongs to.
const scan = z.object({ payload: z.string().trim().min(1).max(100) });
router.post('/resolve', requirePermission('donors:view', 'recipients:view'), validate(scan), async (req, res) => {
  ok(res, await qr.resolve(req, req.valid.body.payload));
});

module.exports = router;
