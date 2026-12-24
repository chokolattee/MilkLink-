// Recipient applications and recipient records.
const mongoose = require('mongoose');
const { Recipient, RecipientApplication, Counter, User } = require('../models');
const ApiError = require('../utils/ApiError');
const { recipientApplication: contract } = require('../config/contracts');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { hasPermission } = require('../utils/permissions');
const { validateAnswers } = require('./questionnaireService');
const fileService = require('./fileService');
const tokens = require('./tokenService');
const audit = require('./auditService');
const notifications = require('./notificationService');
const common = require('./applicationCommon');
const requestService = require('./requestService');
const requestRules = require('../utils/requestRules');
const { withTransaction } = require('../utils/transaction');

const STAFF_PERMS = ['recipients.manage', 'requests.manage'];
const OPEN_STATUSES = ['Submitted', 'UnderReview', 'ForCorrection'];

const DOCUMENT_FIELDS = {
  prescription: 'recipient-prescription',
  clinicalAbstract: 'recipient-clinical-abstract',
  counseling: 'recipient-counseling',
  supportingDocuments: 'recipient-supporting-document',
};

// First-time recipient requirements and the file category of each.
const REQUIREMENTS = {
  clinicalAbstract: { label: 'Clinical Abstract', category: 'recipient-clinical-abstract' },
  prescription: { label: 'Prescription', category: 'recipient-prescription' },
  counseling: { label: 'Counseling Documentation', category: 'recipient-counseling' },
};

/** Labels of first-time requirements not yet Verified; empty when complete or not first-time. */
function missingRequirements(app) {
  if (!app || app.isFirstTime === false) return [];
  const req = app.requirements || {};
  return Object.entries(REQUIREMENTS)
    .filter(([key]) => !req[key] || req[key].status !== 'Verified')
    .map(([, r]) => r.label);
}

/**
 * True when this child already had an approved application (a returning
 * recipient). Matched on the child's name and date of birth, as duplicates are.
 */
async function hadApprovedApplication(child, session) {
  const previous = await Recipient.find({ 'child.name': child.name, 'child.dateOfBirth': child.dateOfBirth })
    .collation({ locale: 'en', strength: 2 })
    .select('_id')
    .session(session || null);
  if (!previous.length) return false;
  return Boolean(await RecipientApplication.exists({ recipient: { $in: previous.map((r) => r._id) }, status: 'Approved' }).session(session || null));
}

// ---------- Submission (public) ----------

async function assertNoOpenApplication(input) {
  const existing = await Recipient.findOne({
    'child.name': input.child.name,
    'child.dateOfBirth': input.child.dateOfBirth,
    'guardian.contactNumber': input.guardian.contactNumber,
    archivedAt: null,
  })
    .collation({ locale: 'en', strength: 2 })
    .populate('application', 'status');
  if (!existing) return;
  if (existing.user || existing.status === 'Active' || OPEN_STATUSES.includes(existing.application?.status)) {
    throw ApiError.conflict('An application for this child already exists. Please contact the Human Milk Bank.');
  }
}

async function submitApplication({ input, files, submissionKey }) {
  const answers = validateAnswers(contract, input.answers);
  const fm = answers.feedingMedical;
  const rq = answers.request;

  const signature = files.signature && files.signature[0];
  if (!signature) throw ApiError.badRequest('Signature is required', [{ field: 'signature', message: 'Draw your signature' }]);
  fileService.assertAllowed(signature, 'signature', 'signature');

  const planned = [{ role: 'signature', file: signature, category: 'signature', publicId: `sig-${submissionKey}`, field: 'signature' }];
  for (const [field, category] of Object.entries(DOCUMENT_FIELDS)) {
    (files[field] || []).forEach((file, i) => {
      fileService.assertAllowed(file, category, `${field}[${i}]`);
      planned.push({ role: field, file, category, publicId: `${field}-${submissionKey}-${i}`, field: `${field}[${i}]` });
    });
  }
  if (!(await RecipientApplication.exists({ submissionKey }))) await assertNoOpenApplication(input);

  return common.runSubmission({
    kind: 'recipient',
    Model: RecipientApplication,
    submissionKey,
    uploads: planned,
    signatureBuffer: signature.buffer,
    persist: async (session, uploaded) => {
      const appId = new mongoose.Types.ObjectId();
      const recipientCode = await Counter.next('RC', session);
      const referenceNumber = await Counter.next('RA', session);
      const created = await common.createFileRecords(uploaded, { model: 'RecipientApplication', id: appId }, session);
      const ids = (role) => created.filter((f) => f.role === role).map((f) => f.doc._id);
      const supporting = { prescription: ids('prescription'), clinicalAbstract: ids('clinicalAbstract'), others: ids('supportingDocuments') };
      const now = new Date();
      const returning = await hadApprovedApplication(input.child, session);
      const requirement = (files) => (files.length ? { files, status: 'Submitted', submittedAt: now } : { files: [], status: 'Missing' });
      const requirements = {
        clinicalAbstract: requirement(supporting.clinicalAbstract),
        prescription: requirement(supporting.prescription),
        counseling: requirement(ids('counseling')),
      };

      const [recipient] = await Recipient.create(
        [
          {
            recipientCode,
            guardian: input.guardian,
            child: input.child,
            registrationDate: now,
            application: appId,
            supportingDocuments: [...supporting.prescription, ...supporting.clinicalAbstract, ...ids('counseling'), ...supporting.others],
          },
        ],
        { session }
      );

      const [app] = await RecipientApplication.create(
        [
          {
            _id: appId,
            referenceNumber,
            submissionKey,
            recipient: recipient._id,
            language: input.language,
            guardian: input.guardian,
            child: input.child,
            feedingMethod: fm.feedingMethod,
            feedingMethodOther: fm.feedingMethodOther || null,
            motherProducingMilk: fm.motherProducingMilk,
            hospitalAdmitted: fm.hospitalAdmitted,
            hospitalName: fm.hospitalAdmitted ? fm.hospitalName || null : null,
            healthcareRecommended: fm.healthcareRecommended,
            reasons: rq.reasons,
            reasonOther: rq.reasonsOther || null,
            whenNeeded: rq.whenNeeded,
            supportingDocuments: supporting,
            isFirstTime: !returning,
            requirements,
            consent: { ...input.consent, signature: created.find((f) => f.role === 'signature').doc._id, version: contract.consentVersion, acceptedAt: now },
            submittedAt: now,
            statusHistory: [{ to: 'Submitted', at: now }],
          },
        ],
        { session }
      );
      await audit.log({ action: 'recipient_application.submitted', entityType: 'RecipientApplication', entityId: app._id, details: { referenceNumber }, session });
      return app;
    },
  });
}

// ---------- Applications ----------

async function loadApplication(id) {
  const fileFields = 'originalFilename category mimeType bytes createdAt';
  const app = await RecipientApplication.findById(id)
    .populate('recipient', 'user recipientCode status')
    .populate('supportingDocuments.prescription', fileFields)
    .populate('supportingDocuments.clinicalAbstract', fileFields)
    .populate('supportingDocuments.others', fileFields)
    .populate('requirements.clinicalAbstract.files requirements.prescription.files requirements.counseling.files', fileFields)
    .populate('reviewNotes.by reviewedBy requirements.clinicalAbstract.verifiedBy requirements.prescription.verifiedBy requirements.counseling.verifiedBy', 'fullName')
    .populate('generatedRequest', 'requestNumber status requestedQuantityMl');
  if (!app) throw ApiError.notFound('Application not found');
  return app;
}

async function getApplicationForUser(req, id) {
  const app = await loadApplication(id);
  if (!common.canAccessApplication(req, 'recipient', app, app.recipient && app.recipient.user, STAFF_PERMS)) {
    throw ApiError.notFound('Application not found');
  }
  return app;
}

async function listApplications(query, pagination) {
  const filter = {};
  if (query.status) filter.status = query.status;
  if (query.pdfStatus) filter['pdf.status'] = query.pdfStatus;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ referenceNumber: rx }, { 'guardian.lastName': rx }, { 'child.name': rx }];
  return paginate(RecipientApplication, filter, pagination, {
    sort: sortFrom(query.sort, { referenceNumber: 'referenceNumber', submittedAt: 'submittedAt', status: 'status', childName: 'child.name' }, { submittedAt: -1 }),
    select: 'referenceNumber recipient guardian.firstName guardian.lastName child.name whenNeeded status submittedAt pdf.status reviewedAt isFirstTime requirements.clinicalAbstract.status requirements.prescription.status requirements.counseling.status',
  });
}

/**
 * Reviews a recipient application. Approval needs the milk requirement
 * assessment: it is saved on the recipient, the application becomes Approved
 * and one Pending milk request is created, all in one transaction. Repeating
 * an approval returns the application with its existing request.
 */
async function reviewApplication(req, id, { status, note, milkAssessment }) {
  const app = await loadApplication(id);
  if (status === 'Approved' && app.status === 'Approved') return app; // repeated approval: nothing new is created
  common.assertTransition(app.status, status);
  if (status === 'Approved') {
    if (!milkAssessment) {
      throw ApiError.badRequest('Complete the milk requirement assessment before approving', [
        { field: 'milkAssessment', message: 'Enter the required milk volume, frequency and number of days' },
      ]);
    }
    const totals = requestRules.assessmentTotals(milkAssessment);
    if (!totals.dailyVolumeMl || !totals.totalMl) throw ApiError.badRequest('The assessment does not give a daily volume and number of days');
    const missing = missingRequirements(app);
    if (missing.length) {
      throw ApiError.conflict(`First-time recipient requirements are not yet verified: ${missing.join(', ')}. Verify every required document before approving.`);
    }
  }
  const from = app.status;
  let generated = null;

  await withTransaction(async (session) => {
    const fresh = await RecipientApplication.findById(app._id).session(session);
    if (fresh.status !== from) throw ApiError.conflict('This application was changed by someone else. Reload it and try again.');
    fresh.status = status;
    fresh.reviewedBy = req.user._id;
    fresh.reviewedAt = new Date();
    fresh.statusHistory.push({ from, to: status, by: req.user._id, note });
    if (note) fresh.reviewNotes.push({ note, by: req.user._id });

    const recipient = await Recipient.findById(app.recipient._id).session(session);
    if (status === 'Rejected') recipient.status = 'Inactive';
    if (status === 'Approved') {
      recipient.status = 'Active';
      const totals = requestRules.assessmentTotals(milkAssessment);
      const start = new Date();
      if (recipient.assessment) recipient.assessmentHistory.push(recipient.assessment);
      recipient.assessment = {
        ...milkAssessment,
        dailyVolumeMl: totals.dailyVolumeMl,
        assessedQuantityMl: totals.totalMl,
        periodStart: start,
        periodEnd: new Date(start.getTime() + milkAssessment.durationDays * 86400000),
        assessedBy: req.user._id,
        assessedAt: start,
      };
    }
    await recipient.save({ session });

    if (status === 'Approved') {
      // Documents are read from the populated application.
      generated = await requestService.createFromApplication({ req, app: { ...fresh.toObject(), supportingDocuments: app.supportingDocuments }, recipient, session });
      fresh.generatedRequest = generated.request._id;
    }
    await fresh.save({ session });
    await audit.log({ req, action: 'recipient_application.reviewed', entityType: 'RecipientApplication', entityId: app._id, details: { from, to: status }, session });
  });

  if (generated && generated.created) await requestService.announceGenerated(generated.request);
  const updated = await loadApplication(id);
  const recipient = { user: updated.recipient && updated.recipient.user };
  if (recipient.user) {
    await notifications.notify(recipient.user, {
      type: 'application.status',
      title: 'Application update',
      body: `Your recipient application ${updated.referenceNumber} is now: ${status}.`,
      link: { entityType: 'RecipientApplication', entityId: updated._id },
      dedupeKey: `recipient-app:${updated._id}:${status}:${updated.statusHistory.length}`,
    });
  }
  return updated;
}

// ---------- Recipient records ----------

async function listRecipients(query, pagination) {
  const filter = {};
  if (query.includeArchived !== 'true') filter.archivedAt = null;
  if (query.status) filter.status = query.status;
  if (query.hasAccount) filter.user = query.hasAccount === 'true' ? { $ne: null } : null;
  const rx = searchRegex(query.q);
  if (rx) {
    filter.$or = [
      { recipientCode: rx }, { 'child.name': rx }, { 'guardian.firstName': rx }, { 'guardian.lastName': rx }, { 'guardian.contactNumber': rx },
    ];
  }
  if (query.latestRequestStatus) filter.latestRequestStatus = query.latestRequestStatus;
  const sort = sortFrom(
    query.sort,
    { recipientCode: 'recipientCode', childName: 'child.name', guardian: 'guardian.lastName', registrationDate: 'registrationDate', status: 'status', latestRequestStatus: 'latestRequestStatus' },
    { registrationDate: -1 }
  );
  // The table shows the latest request number beside its status.
  return paginate(Recipient, filter, pagination, { sort, populate: { path: 'latestRequest', select: 'requestNumber requestDate status' } });
}

async function getRecipient(id) {
  const r = await Recipient.findById(id).populate('application', 'referenceNumber status submittedAt pdf.status');
  if (!r) throw ApiError.notFound('Recipient not found');
  return r;
}

async function getMyRecipient(user) {
  if (!user.recipient) throw ApiError.notFound('No recipient profile is linked to this account');
  return getRecipient(user.recipient);
}

async function updateRecipient(req, id, changes) {
  const r = await getRecipient(id);
  if (r.archivedAt) throw ApiError.conflict('Archived recipients cannot be edited');
  const isSelf = req.user.recipient && String(req.user.recipient) === String(r._id);
  if (!isSelf && !hasPermission(req.user, 'recipients:edit')) throw ApiError.forbidden();
  for (const key of ['contactNumber', 'email', 'street', 'barangay', 'city', 'province']) {
    if (changes[key] !== undefined) r.guardian[key] = changes[key];
  }
  await r.save();
  await audit.log({ req, action: 'recipient.updated', entityType: 'Recipient', entityId: r._id, details: { fields: Object.keys(changes) } });
  return r;
}

/** Assessment is staff-only; the previous assessment is kept in history. */
async function setAssessment(req, id, input) {
  const r = await getRecipient(id);
  if (r.status !== 'Active') throw ApiError.conflict('Only active recipients can be assessed');
  if (r.assessment) r.assessmentHistory.push(r.assessment);
  r.assessment = { ...input, assessedBy: req.user._id, assessedAt: new Date() };
  await r.save();
  await audit.log({ req, action: 'recipient.assessed', entityType: 'Recipient', entityId: r._id, details: { assessedQuantityMl: input.assessedQuantityMl } });
  if (r.user) {
    await notifications.notify(r.user, {
      type: 'recipient.assessment',
      title: 'Assessment updated',
      body: 'Your assessment information was updated. Open MilkLink for details.',
      link: { entityType: 'Recipient', entityId: r._id },
    });
  }
  return r;
}

async function archiveRecipient(req, id) {
  const r = await getRecipient(id);
  if (r.archivedAt) return r;
  r.archivedAt = new Date();
  r.archivedBy = req.user._id;
  r.status = 'Archived';
  r.accountStatus = 'Archived';
  await r.save();
  if (r.user) {
    await User.updateOne({ _id: r.user }, { $set: { accountStatus: 'Archived' }, $inc: { tokenVersion: 1 } });
    await tokens.revokeAllForUser(r.user);
  }
  await audit.log({ req, action: 'recipient.archived', entityType: 'Recipient', entityId: r._id });
  return r;
}

/**
 * Adds a required document to a first-time application, uploaded by the
 * applicant (own application) or by permitted staff. The file is stored
 * privately and linked to this application only.
 */
async function uploadRequirement(req, id, type, file) {
  if (!REQUIREMENTS[type]) throw ApiError.badRequest('Unknown requirement');
  if (!file) throw ApiError.badRequest('Attach the document in the "file" field');
  const app = await getApplicationForUser(req, id);
  const isOwner = req.user && app.recipient && app.recipient.user && String(app.recipient.user) === String(req.user._id);
  if (!isOwner && !hasPermission(req.user, 'recipient-applications:review')) throw ApiError.forbidden();
  if (['Approved', 'Rejected'].includes(app.status)) throw ApiError.conflict(`This application is already ${app.status}`);
  if (app.requirements && app.requirements[type] && app.requirements[type].status === 'Verified') {
    throw ApiError.conflict(`${REQUIREMENTS[type].label} is already verified`);
  }
  fileService.assertAllowed(file, REQUIREMENTS[type].category, 'file');
  const doc = await fileService.createFile(file, REQUIREMENTS[type].category, {
    uploadedBy: req.user._id,
    related: { model: 'RecipientApplication', id: app._id },
    protectedRecord: true,
  });
  const now = new Date();
  await RecipientApplication.updateOne(
    { _id: app._id },
    {
      $push: { [`requirements.${type}.files`]: doc._id },
      $set: { [`requirements.${type}.status`]: 'Submitted', [`requirements.${type}.submittedAt`]: now, [`requirements.${type}.verifiedBy`]: null, [`requirements.${type}.verifiedAt`]: null },
    }
  );
  await audit.log({ req, action: 'recipient_application.requirement_uploaded', entityType: 'RecipientApplication', entityId: app._id, details: { requirement: type, file: doc._id } });
  return loadApplication(id);
}

/** Staff verify or reject one submitted requirement. Rejection needs remarks. */
async function verifyRequirement(req, id, type, { status, remarks }) {
  if (!REQUIREMENTS[type]) throw ApiError.badRequest('Unknown requirement');
  const app = await loadApplication(id);
  if (['Approved', 'Rejected'].includes(app.status)) throw ApiError.conflict(`This application is already ${app.status}`);
  const current = app.requirements && app.requirements[type];
  if (!current || !current.files || !current.files.length) throw ApiError.conflict(`No ${REQUIREMENTS[type].label} has been submitted yet`);
  if (status === 'Rejected' && !(remarks && remarks.trim())) throw ApiError.badRequest('Give the reason the document was not accepted', [{ field: 'remarks', message: 'Required' }]);
  const from = current.status;
  await RecipientApplication.updateOne(
    { _id: app._id },
    {
      $set: {
        [`requirements.${type}.status`]: status,
        [`requirements.${type}.verifiedBy`]: req.user._id,
        [`requirements.${type}.verifiedAt`]: new Date(),
        [`requirements.${type}.remarks`]: remarks || '',
      },
    }
  );
  await audit.log({ req, action: 'recipient_application.requirement_verified', entityType: 'RecipientApplication', entityId: app._id, details: { requirement: type, from, to: status } });
  const updated = await loadApplication(id);
  if (status === 'Rejected' && updated.recipient && updated.recipient.user) {
    await notifications.notify(updated.recipient.user, {
      type: 'application.requirement',
      title: 'Document needs attention',
      body: `Your ${REQUIREMENTS[type].label} for application ${updated.referenceNumber} was not accepted. Open MilkLink for details.`,
      link: { entityType: 'RecipientApplication', entityId: updated._id },
    });
  }
  return updated;
}

/** Milk may not be reserved or dispensed while the recipient's first-time requirements are incomplete. */
async function assertRequirementsComplete(recipientId, session) {
  const recipient = await Recipient.findById(recipientId).select('application').session(session || null);
  if (!recipient || !recipient.application) return;
  // lean(): applications approved before requirements were tracked have no
  // `requirements` stored and were approved under the earlier rules.
  const app = await RecipientApplication.findById(recipient.application).select('isFirstTime requirements status').lean().session(session || null);
  if (!app || !app.requirements) return;
  const missing = missingRequirements(app);
  if (missing.length) {
    throw ApiError.conflict(`First-time recipient requirements are incomplete: ${missing.join(', ')}. Milk cannot be reserved or dispensed yet.`);
  }
}

async function myApplications(user) {
  if (!user.recipient) return [];
  return RecipientApplication.find({ recipient: user.recipient }).sort({ submittedAt: -1 });
}

module.exports = {
  STAFF_PERMS,
  submitApplication,
  getApplicationForUser,
  listApplications,
  reviewApplication,
  listRecipients,
  getRecipient,
  getMyRecipient,
  updateRecipient,
  setAssessment,
  archiveRecipient,
  myApplications,
  REQUIREMENTS,
  missingRequirements,
  uploadRequirement,
  verifyRequirement,
  assertRequirementsComplete,
};
