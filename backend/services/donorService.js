// Donor applications and donor records.
const mongoose = require('mongoose');
const { Donor, DonorApplication, Counter, User, File } = require('../models');
const ApiError = require('../utils/ApiError');
const { donorApplication: contract } = require('../config/contracts');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { hasPermission } = require('../utils/permissions');
const { validateAnswers } = require('./questionnaireService');
const fileService = require('./fileService');
const audit = require('./auditService');
const notifications = require('./notificationService');
const common = require('./applicationCommon');
const env = require('../config/env');
const rules = require('../utils/workflowRules');

/** Postpartum eligibility of a donor, from the recorded child dates of birth. */
function postpartumOf(children, now = new Date()) {
  return rules.postpartumEligibility(children, env.policies.donorPostpartumEligibilityMonths, now);
}

const STAFF_PERMS = ['donors.manage'];
const OPEN_STATUSES = ['Submitted', 'UnderReview', 'ForCorrection'];

// ---------- Submission (public) ----------

async function assertNoOpenApplication(personal) {
  const existing = await Donor.findOne({
    firstName: personal.firstName,
    lastName: personal.lastName,
    dateOfBirth: personal.dateOfBirth,
    archivedAt: null,
  })
    .collation({ locale: 'en', strength: 2 })
    .populate('latestApplication', 'status');
  if (!existing) return;
  if (existing.user || existing.verificationStatus === 'Verified' || OPEN_STATUSES.includes(existing.latestApplication?.status)) {
    throw ApiError.conflict('An application or donor record for this person already exists. Please contact the Human Milk Bank.');
  }
}

async function submitApplication({ input, files, submissionKey }) {
  const answers = validateAnswers(contract, input.answers);
  // Same postpartum rule as screening and staff assessment. Only a recorded date
  // past the period blocks registration; a missing date is left for staff to assess.
  const postpartum = postpartumOf(input.children);
  if (!postpartum.unknown && !postpartum.eligible) {
    throw ApiError.badRequest(`Not eligible for donor screening: ${postpartum.reason}`, [{ field: 'children', message: postpartum.reason }]);
  }
  const signature = files.signature && files.signature[0];
  if (!signature) throw ApiError.badRequest('Signature is required', [{ field: 'signature', message: 'Draw your signature' }]);
  const labDocuments = files.labDocuments || [];

  // Validate every file before anything is uploaded.
  fileService.assertAllowed(signature, 'signature', 'signature');
  labDocuments.forEach((f, i) => fileService.assertAllowed(f, 'donor-lab-document', `labDocuments[${i}]`));
  if (!(await DonorApplication.exists({ submissionKey }))) await assertNoOpenApplication(input.personal);

  const uploads = [
    { role: 'signature', file: signature, category: 'signature', publicId: `sig-${submissionKey}`, field: 'signature' },
    ...labDocuments.map((file, i) => ({ role: 'lab', file, category: 'donor-lab-document', publicId: `lab-${submissionKey}-${i}`, field: `labDocuments[${i}]` })),
  ];

  return common.runSubmission({
    kind: 'donor',
    Model: DonorApplication,
    submissionKey,
    uploads,
    signatureBuffer: signature.buffer,
    persist: async (session, uploaded) => {
      const appId = new mongoose.Types.ObjectId();
      const donorCode = await Counter.next('DN', session);
      const referenceNumber = await Counter.next('DA', session);
      const files = await common.createFileRecords(uploaded, { model: 'DonorApplication', id: appId }, session);
      const signatureId = files.find((f) => f.role === 'signature').doc._id;
      const labIds = files.filter((f) => f.role === 'lab').map((f) => f.doc._id);
      const p = input.personal;
      const now = new Date();

      const [donor] = await Donor.create(
        [
          {
            donorCode,
            firstName: p.firstName,
            middleName: p.middleName,
            lastName: p.lastName,
            dateOfBirth: p.dateOfBirth,
            contactNumber: p.contactNumber,
            email: p.email,
            address: input.address,
            donorType: input.donorType,
            children: input.children,
            applicationDate: now,
            latestApplication: appId,
          },
        ],
        { session }
      );

      const [app] = await DonorApplication.create(
        [
          {
            _id: appId,
            referenceNumber,
            submissionKey,
            donor: donor._id,
            language: input.language,
            personal: { ...p, address: input.address, donorType: input.donorType },
            children: input.children,
            answers,
            labDocuments: labIds,
            consent: { ...input.consent, signature: signatureId, version: contract.consentVersion, acceptedAt: now },
            submittedAt: now,
            statusHistory: [{ to: 'Submitted', at: now }],
          },
        ],
        { session }
      );
      await audit.log({ action: 'donor_application.submitted', entityType: 'DonorApplication', entityId: app._id, details: { referenceNumber }, session });
      return app;
    },
  });
}

// ---------- Applications (staff and owner) ----------

async function loadApplication(id) {
  const app = await DonorApplication.findById(id)
    .populate('donor', 'user donorCode firstName lastName eligibilityStatus verificationStatus')
    .populate('labDocuments', 'originalFilename category mimeType bytes createdAt')
    .populate('screeningResults.document', 'originalFilename category mimeType bytes createdAt')
    .populate('reviewNotes.by screeningResults.recordedBy screeningResults.updatedBy screeningResults.edits.by reviewedBy', 'fullName');
  if (!app) throw ApiError.notFound('Application not found');
  return app;
}

async function getApplicationForUser(req, id) {
  const app = await loadApplication(id);
  if (!common.canAccessApplication(req, 'donor', app, app.donor && app.donor.user, STAFF_PERMS)) {
    throw ApiError.notFound('Application not found');
  }
  return app;
}

async function listApplications(query, pagination) {
  const filter = {};
  if (query.status) filter.status = query.status;
  if (query.pdfStatus) filter['pdf.status'] = query.pdfStatus;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ referenceNumber: rx }, { 'personal.firstName': rx }, { 'personal.lastName': rx }];
  return paginate(DonorApplication, filter, pagination, {
    sort: sortFrom(query.sort, { referenceNumber: 'referenceNumber', submittedAt: 'submittedAt', status: 'status', lastName: 'personal.lastName' }, { submittedAt: -1 }),
    select: 'referenceNumber donor personal.firstName personal.lastName personal.donorType status submittedAt pdf.status reviewedAt',
  });
}

async function reviewApplication(req, id, { status, note }) {
  const app = await loadApplication(id);
  common.assertTransition(app.status, status);
  const from = app.status;
  app.status = status;
  app.reviewedBy = req.user._id;
  app.reviewedAt = new Date();
  app.statusHistory.push({ from, to: status, by: req.user._id, note });
  if (note) app.reviewNotes.push({ note, by: req.user._id });
  await app.save();

  const donor = await Donor.findById(app.donor._id);
  if (status === 'Approved') donor.verificationStatus = 'Verified';
  await donor.save();

  await audit.log({ req, action: 'donor_application.reviewed', entityType: 'DonorApplication', entityId: app._id, details: { from, to: status } });
  await promoteIfEligible(req, app, donor);
  if (donor.user) {
    await notifications.notify(donor.user, {
      type: 'application.status',
      title: 'Application update',
      body: `Your donor application ${app.referenceNumber} is now: ${status}.`,
      link: { entityType: 'DonorApplication', entityId: app._id },
      dedupeKey: `donor-app:${app._id}:${status}:${app.statusHistory.length}`,
    });
  }
  return app;
}

/**
 * Staff upload a laboratory document for this application. Results are then
 * encoded manually (no OCR) and reference the document by id.
 */
async function uploadLabDocument(req, id, file) {
  if (!file) throw ApiError.badRequest('Attach the laboratory document in the "file" field');
  const app = await DonorApplication.findById(id).select('_id');
  if (!app) throw ApiError.notFound('Application not found');
  fileService.assertAllowed(file, 'donor-lab-document', 'file');
  const doc = await fileService.createFile(file, 'donor-lab-document', {
    uploadedBy: req.user._id,
    related: { model: 'DonorApplication', id: app._id },
    protectedRecord: true,
  });
  await audit.log({ req, action: 'donor_application.lab_document_uploaded', entityType: 'DonorApplication', entityId: app._id, details: { file: doc._id } });
  return { _id: doc._id, originalFilename: doc.originalFilename, mimeType: doc.mimeType, bytes: doc.bytes, createdAt: doc.createdAt };
}

/** The document must be a laboratory file of this same application. */
async function labDocumentOf(app, documentId) {
  if (!documentId) return undefined;
  const doc = await File.findOne({ _id: documentId, 'related.model': 'DonorApplication', 'related.id': app._id, deletedAt: null }).select('_id');
  if (!doc) throw ApiError.badRequest('The laboratory document does not belong to this application', [{ field: 'documentId', message: 'Not found' }]);
  return doc._id;
}

async function addScreeningResult(req, id, input) {
  const app = await loadApplication(id);
  const { documentId, ...fields } = input;
  const document = await labDocumentOf(app, documentId);
  app.screeningResults.push({ ...fields, document, recordedBy: req.user._id, recordedAt: new Date() });
  await app.save();
  await audit.log({
    req,
    action: 'donor_application.screening_recorded',
    entityType: 'DonorApplication',
    entityId: app._id,
    details: { test: input.test, result: input.result, entry: 'Manual', document: document || null },
  });
  if (await promoteIfEligible(req, app)) return loadApplication(id);
  // First blood screening result: waiting donations move to DonorScreening.
  await require('./donationService').syncDonorDonations(req, app.donor._id || app.donor);
  return app;
}

const CORRECTABLE = ['test', 'result', 'date', 'notes', 'laboratory', 'labReference'];

/**
 * Staff correct a manually encoded result. The previous values, the staff
 * account and the time are kept on the result and in the audit log.
 */
async function correctScreeningResult(req, id, resultId, input) {
  const app = await loadApplication(id);
  const entry = app.screeningResults.id(resultId);
  if (!entry) throw ApiError.notFound('Screening result not found');
  const previous = {};
  for (const k of CORRECTABLE) {
    if (input[k] === undefined) continue;
    const before = entry[k] instanceof Date ? entry[k].toISOString() : entry[k];
    const after = input[k] instanceof Date ? input[k].toISOString() : input[k];
    if (String(before ?? '') === String(after ?? '')) continue;
    previous[k] = before ?? null;
    entry[k] = input[k];
  }
  if (input.documentId !== undefined) {
    const document = await labDocumentOf(app, input.documentId);
    if (String(entry.document && (entry.document._id || entry.document)) !== String(document)) {
      previous.document = entry.document ? entry.document._id || entry.document : null;
      entry.document = document;
    }
  }
  if (!Object.keys(previous).length) throw ApiError.badRequest('Nothing changed');
  const now = new Date();
  entry.updatedBy = req.user._id;
  entry.updatedAt = now;
  entry.edits.push({ by: req.user._id, at: now, previous, reason: input.reason });
  await app.save();
  await audit.log({
    req,
    action: 'donor_application.screening_corrected',
    entityType: 'DonorApplication',
    entityId: app._id,
    details: { resultId, changed: Object.keys(previous), previous, reason: input.reason },
  });
  if (await promoteIfEligible(req, app)) return loadApplication(id);
  return loadApplication(id);
}

/**
 * True when screening is complete and passed: at least one result is recorded,
 * and the latest result for every test is Passed (none Pending or Failed).
 */
function screeningPassed(results) {
  if (!results || results.length === 0) return false;
  const latest = new Map();
  for (const r of results) {
    const key = String(r.test).trim().toLowerCase();
    const prev = latest.get(key);
    const at = new Date(r.date).getTime();
    if (!prev || at >= new Date(prev.date).getTime()) latest.set(key, r);
  }
  return [...latest.values()].every((r) => r.result === 'Passed');
}

/**
 * Moves a donor from Pending to Qualified once the application is Approved
 * (donor Verified), screening has passed and the recorded child date of birth
 * is still within the postpartum period. Never overrides a staff decision
 * (Deferred or Disqualified) and never decides without a recorded date.
 * Returns true when the donor was promoted.
 */
async function promoteIfEligible(req, app, donorDoc) {
  if (app.status !== 'Approved' || !screeningPassed(app.screeningResults)) return false;
  const donor = donorDoc || (await Donor.findById(app.donor._id || app.donor));
  if (!donor || donor.archivedAt) return false;
  if (donor.verificationStatus !== 'Verified' || donor.eligibilityStatus !== 'Pending') return false;
  if (!postpartumOf(donor.children).eligible) return false; // staff assess it manually
  const now = new Date();
  donor.eligibilityStatus = 'Qualified';
  donor.eligibilityDecidedBy = req && req.user ? req.user._id : null;
  donor.eligibilityDecidedAt = now;
  donor.eligibilityHistory.push({ from: 'Pending', to: 'Qualified', by: donor.eligibilityDecidedBy, at: now, note: 'Screening passed and application approved' });
  await donor.save();
  await audit.log({ req, action: 'donor.eligibility_decided', entityType: 'Donor', entityId: donor._id, details: { from: 'Pending', to: 'Qualified', automatic: true, application: app._id } });
  await require('./donationService').syncDonorDonations(req, donor._id);
  if (donor.user) {
    await notifications.notify(donor.user, {
      type: 'donor.eligibility',
      title: 'Eligibility update',
      body: 'Your donor eligibility status was updated. Open MilkLink for details.',
      link: { entityType: 'Donor', entityId: donor._id },
    });
  }
  return true;
}

// ---------- Donor records ----------

async function listDonors(query, pagination) {
  const filter = {};
  if (query.includeArchived !== 'true') filter.archivedAt = null;
  for (const key of ['eligibilityStatus', 'verificationStatus', 'donorType']) if (query[key]) filter[key] = query[key];
  if (query.hasAccount) filter.user = query.hasAccount === 'true' ? { $ne: null } : null;
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ donorCode: rx }, { firstName: rx }, { lastName: rx }, { contactNumber: rx }];
  const sort = sortFrom(
    query.sort,
    { donorCode: 'donorCode', lastName: 'lastName', applicationDate: 'applicationDate', eligibilityStatus: 'eligibilityStatus', donorType: 'donorType' },
    { applicationDate: -1 }
  );
  return paginate(Donor, filter, pagination, { sort });
}

async function getDonor(id) {
  const donor = await Donor.findById(id)
    .populate('latestApplication', 'referenceNumber status submittedAt pdf.status')
    .populate('eligibilityDecidedBy eligibilityHistory.by', 'fullName');
  if (!donor) throw ApiError.notFound('Donor not found');
  return donor;
}

/** Latest blood screening entries recorded on the donor's applications. */
async function bloodScreeningOf(donorId) {
  const app = await DonorApplication.findOne({ donor: donorId, 'screeningResults.0': { $exists: true } })
    .sort({ submittedAt: -1 })
    .select('screeningResults.test screeningResults.result screeningResults.date');
  const results = app ? app.screeningResults : [];
  return {
    recorded: results.length > 0,
    count: results.length,
    lastTestedAt: results.length ? new Date(Math.max(...results.map((r) => new Date(r.date).getTime()))) : null,
  };
}

/**
 * Donor record as shown to staff and to the donor: the stored record plus the
 * postpartum eligibility check, blood screening progress and the screening
 * decision (status, remarks, assigned personnel, assessment date).
 */
async function donorView(donor) {
  const json = donor.toJSON();
  const decidedBy = donor.eligibilityDecidedBy;
  return {
    ...json,
    postpartumEligibility: postpartumOf(donor.children),
    bloodScreening: await bloodScreeningOf(donor._id),
    screeningDecision: {
      status: donor.eligibilityStatus,
      remarks: donor.eligibilityNotes || '',
      decidedBy: decidedBy ? { _id: decidedBy._id || decidedBy, fullName: decidedBy.fullName || null } : null,
      decidedAt: donor.eligibilityDecidedAt,
    },
    stage: rules.donorStage(donor.eligibilityStatus, false),
  };
}

async function getDonorView(id) {
  const donor = await getDonor(id);
  const view = await donorView(donor);
  view.stage = rules.donorStage(donor.eligibilityStatus, view.bloodScreening.recorded);
  return view;
}

async function getMyDonor(user) {
  if (!user.donor) throw ApiError.notFound('No donor profile is linked to this account');
  return getDonor(user.donor);
}

/** Profile edits never touch the signed application snapshot. */
async function updateDonor(req, id, changes) {
  const donor = await getDonor(id);
  if (donor.archivedAt) throw ApiError.conflict('Archived donors cannot be edited');
  const isSelf = req.user.donor && String(req.user.donor) === String(donor._id);
  if (!isSelf && !hasPermission(req.user, 'donors:edit')) throw ApiError.forbidden();

  for (const key of ['contactNumber', 'address', 'donorType']) if (changes[key] !== undefined) donor[key] = changes[key];
  if (changes.email !== undefined) donor.email = changes.email;
  await donor.save();
  await audit.log({ req, action: 'donor.updated', entityType: 'Donor', entityId: donor._id, details: { fields: Object.keys(changes) } });
  return donor;
}

async function addChild(req, id, child) {
  const donor = await getDonor(id);
  donor.children.push(child);
  await donor.save();
  await audit.log({ req, action: 'donor.child_added', entityType: 'Donor', entityId: donor._id });
  return donor;
}

/**
 * Records the donor screening decision. Deferral and disqualification need
 * remarks. Qualified needs recorded blood screening and a recorded child date
 * of birth within the postpartum period; the decision itself stays with staff.
 */
async function setEligibility(req, id, { eligibilityStatus, notes }) {
  const donor = await getDonor(id);
  if (donor.verificationStatus !== 'Verified') throw ApiError.conflict('Approve the donor application before deciding eligibility');
  const problem = rules.eligibilityDecisionError(eligibilityStatus, notes);
  if (problem) throw ApiError.badRequest(problem, [{ field: 'notes', message: problem }]);
  if (eligibilityStatus === 'Qualified') {
    const postpartum = postpartumOf(donor.children);
    if (postpartum.unknown) throw ApiError.conflict(`Cannot qualify this donor: ${postpartum.reason} Record the child's date of birth first.`);
    if (!postpartum.eligible) throw ApiError.conflict(`Cannot qualify this donor: ${postpartum.reason}`);
    if (!(await bloodScreeningOf(donor._id)).recorded) {
      throw ApiError.conflict('Record the donor blood screening results before qualifying this donor');
    }
  }
  const from = donor.eligibilityStatus;
  const now = new Date();
  donor.eligibilityStatus = eligibilityStatus;
  donor.eligibilityNotes = notes || '';
  donor.eligibilityDecidedBy = req.user._id;
  donor.eligibilityDecidedAt = now;
  donor.eligibilityHistory.push({ from, to: eligibilityStatus, by: req.user._id, at: now, note: notes });
  await donor.save();
  await audit.log({ req, action: 'donor.eligibility_decided', entityType: 'Donor', entityId: donor._id, details: { from, to: eligibilityStatus, remarks: notes || null } });
  // The decision drives the donor's waiting donations: Qualified moves their milk
  // from stage A to B and batches it; any other decision keeps it in stage A.
  await require('./donationService').syncDonorDonations(req, donor._id);
  if (donor.user) {
    await notifications.notify(donor.user, {
      type: 'donor.eligibility',
      title: 'Eligibility update',
      body: 'Your donor eligibility status was updated. Open MilkLink for details.',
      link: { entityType: 'Donor', entityId: donor._id },
    });
  }
  return donor;
}

/** Archives without deleting history; also disables the linked login. */
async function archiveDonor(req, id) {
  const donor = await getDonor(id);
  if (donor.archivedAt) return donor;
  donor.archivedAt = new Date();
  donor.archivedBy = req.user._id;
  donor.accountStatus = 'Archived';
  await donor.save();
  if (donor.user) {
    await User.updateOne({ _id: donor.user }, { $set: { accountStatus: 'Archived' }, $inc: { tokenVersion: 1 } });
    await require('./tokenService').revokeAllForUser(donor.user);
  }
  await audit.log({ req, action: 'donor.archived', entityType: 'Donor', entityId: donor._id });
  return donor;
}

async function myApplications(user) {
  if (!user.donor) return [];
  return DonorApplication.find({ donor: user.donor }).sort({ submittedAt: -1 }).select('-submissionKey');
}

module.exports = {
  STAFF_PERMS,
  postpartumOf,
  bloodScreeningOf,
  donorView,
  getDonorView,
  submitApplication,
  getApplicationForUser,
  listApplications,
  reviewApplication,
  addScreeningResult,
  correctScreeningResult,
  uploadLabDocument,
  listDonors,
  getDonor,
  getMyDonor,
  updateDonor,
  addChild,
  setEligibility,
  archiveDonor,
  myApplications,
};
