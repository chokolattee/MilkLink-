const express = require('express');
const c = require('../controllers/applicationController');
const { authenticate, optionalAuth, requireProfile, requirePermission } = require('../middleware/auth');
const { validate } = require('../middleware/validate');
const { upload, handleUpload } = require('../middleware/upload');
const { publicSubmissionLimiter } = require('../middleware/rateLimits');
const v = require('../validators/applicationValidators');

const id = validate(v.idParam, 'params');

/**
 * Review decisions need their own action: Approved needs "approve", Rejected
 * needs "reject", any other status (UnderReview, ForCorrection) needs "review".
 * Runs after body validation so the status is known.
 */
const decisionAction = (module) => (req, res, next) => {
  const status = req.valid && req.valid.body && req.valid.body.status;
  const action = status === 'Approved' ? 'approve' : status === 'Rejected' ? 'reject' : 'review';
  return requirePermission(`${module}:${action}`)(req, res, next);
};

function build(kind, { module, fileFields, extra }) {
  const router = express.Router();
  const staff = [authenticate(), requirePermission(`${module}:view`)];

  // Public: applicants have no account yet.
  router.post('/', publicSubmissionLimiter, handleUpload(upload.fields(fileFields)), c.submit(kind));

  router.get('/', ...staff, validate(v.listApplications, 'query'), c.list(kind));
  router.get('/mine', authenticate(), requireProfile(kind), c.mine(kind));

  // Owner, permitted staff, or an applicant holding X-Applicant-Token.
  router.get('/:id', id, optionalAuth, c.getOne(kind));
  router.get('/:id/pdf', id, optionalAuth, c.pdf(kind));
  router.post('/:id/pdf/retry', publicSubmissionLimiter, id, optionalAuth, c.retryPdf(kind));

  router.patch('/:id/review', id, ...staff, validate(v.review), decisionAction(module), c.review(kind));
  if (extra) extra(router);
  return router;
}

const donorApplications = build('donor', {
  module: 'donor-applications',
  fileFields: [
    { name: 'signature', maxCount: 1 },
    { name: 'labDocuments', maxCount: 5 },
  ],
  // Screening results: application reviewers, or laboratory staff who record donation screening.
  // Results are encoded manually (no OCR); the lab document is uploaded separately and referenced.
  extra: (router) => {
    const lab = [authenticate(), requirePermission('donor-applications:review', 'donations:review')];
    router.post('/:id/screening/document', id, ...lab, handleUpload(upload.single('file')), c.uploadLabDocument);
    router.post('/:id/screening', id, ...lab, validate(v.screeningResult), c.addScreening);
    router.patch('/:id/screening/:resultId', validate(v.screeningParams, 'params'), ...lab, validate(v.screeningCorrection), c.correctScreening);
  },
});

const recipientApplications = build('recipient', {
  module: 'recipient-applications',
  fileFields: [
    { name: 'signature', maxCount: 1 },
    { name: 'prescription', maxCount: 3 },
    { name: 'clinicalAbstract', maxCount: 3 },
    { name: 'counseling', maxCount: 3 },
    { name: 'supportingDocuments', maxCount: 5 },
  ],
  // First-time requirements: the applicant (own application) or reviewers upload;
  // only reviewers verify. The service checks ownership for applicants.
  extra: (router) => {
    const requirement = validate(v.requirementParams, 'params');
    router.post('/:id/requirements/:type', requirement, authenticate(), handleUpload(upload.single('file')), c.uploadRequirement);
    router.patch(
      '/:id/requirements/:type',
      requirement,
      authenticate(),
      requirePermission('recipient-applications:review'),
      validate(v.requirementDecision),
      c.verifyRequirement
    );
  },
});

module.exports = { donorApplications, recipientApplications };
