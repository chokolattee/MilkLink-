const express = require('express');
const c = require('../controllers/applicationController');
const { authenticate, optionalAuth, requireRole, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { publicSubmissionLimiter } = require('../middleware/rateLimits');
const v = require('../validators/applicationValidators');

const id = validate(v.idParam, 'params');

function build(kind, { staffPerms, ownerRole, fileFields, extra }) {
  const router = express.Router();
  const staff = [authenticate(), requirePermission(...staffPerms)];

  // Public: applicants have no account yet.
  router.post('/', publicSubmissionLimiter, handleUpload(upload.fields(fileFields)), c.submit(kind));

  router.get('/', ...staff, validate(v.listApplications, 'query'), c.list(kind));
  router.get('/mine', authenticate(), requireRole(ownerRole), c.mine(kind));

  // Owner, permitted staff, or an applicant holding X-Applicant-Token.
  router.get('/:id', id, optionalAuth, c.getOne(kind));
  router.get('/:id/pdf', id, optionalAuth, c.pdf(kind));
  router.post('/:id/pdf/retry', publicSubmissionLimiter, id, optionalAuth, c.retryPdf(kind));

  router.patch('/:id/review', id, ...staff, validate(v.review), c.review(kind));
  if (extra) extra(router);
  return router;
}

const donorApplications = build('donor', {
  staffPerms: ['donors.manage'],
  ownerRole: 'Donor',
  fileFields: [
    { name: 'signature', maxCount: 1 },
    { name: 'labDocuments', maxCount: 5 },
  ],
  extra: (router) =>
    router.post('/:id/screening', id, authenticate(), requirePermission('donors.manage', 'laboratory.manage'), validate(v.screeningResult), c.addScreening),
});

const recipientApplications = build('recipient', {
  staffPerms: ['recipients.manage'],
  ownerRole: 'Recipient',
  fileFields: [
    { name: 'signature', maxCount: 1 },
    { name: 'prescription', maxCount: 3 },
    { name: 'clinicalAbstract', maxCount: 3 },
    { name: 'supportingDocuments', maxCount: 5 },
  ],
});

module.exports = { donorApplications, recipientApplications };
