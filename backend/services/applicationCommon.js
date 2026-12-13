// Shared logic for donor and recipient applications: review transitions,
// PDF access, and the retry-safe submission skeleton.
const { File } = require('../models');
const ApiError = require('../utils/ApiError');
const { hasPermission } = require('../utils/permissions');
const { withTransaction } = require('../utils/transaction');
const tokens = require('./tokenService');
const fileService = require('./fileService');
const fileAccess = require('./fileAccessService');
const { ensureApplicationPdf } = require('./pdf/applicationPdfService');

const TRANSITIONS = {
  Submitted: ['UnderReview', 'ForCorrection', 'Approved', 'Rejected'],
  UnderReview: ['ForCorrection', 'Approved', 'Rejected'],
  ForCorrection: ['UnderReview', 'Rejected'],
  Approved: [],
  Rejected: [],
};

function assertTransition(from, to) {
  if (!(TRANSITIONS[from] || []).includes(to)) {
    throw ApiError.conflict(`Cannot change application status from ${from} to ${to}`);
  }
}

/** Public summary returned to the applicant after submission. */
function submissionResult(kind, app) {
  return {
    applicationId: app._id,
    referenceNumber: app.referenceNumber,
    status: app.status,
    submittedAt: app.submittedAt,
    pdfStatus: app.pdf.status,
    // Lets the applicant (who has no account yet) fetch their own PDF for 24 hours.
    applicantToken: tokens.signApplicantToken(kind, app._id),
  };
}

/**
 * Runs a submission so a client retry with the same Idempotency-Key never
 * creates a second application:
 *  1. An existing application with this key is returned as-is (PDF retried if needed).
 *  2. Files go to Cloudinary under IDs derived from the key (re-uploads overwrite).
 *  3. All database writes happen in one transaction.
 *  4. The PDF is generated after commit; failure leaves pdf.status = Failed.
 */
async function runSubmission({ kind, Model, submissionKey, uploads: plannedUploads, persist, signatureBuffer }) {
  const existing = await Model.findOne({ submissionKey });
  if (existing) return submissionResult(kind, await ensureApplicationPdf(kind, existing._id));

  const uploaded = [];
  let app;
  try {
    for (const p of plannedUploads) {
      // eslint-disable-next-line no-await-in-loop
      const result = await fileService.uploadToCloud(p.file, p.category, { publicId: p.publicId, overwrite: true, field: p.field });
      uploaded.push({ ...p, result });
    }
    app = await withTransaction((session) => persist(session, uploaded));
  } catch (err) {
    if (err && err.code === 11000 && err.keyPattern && err.keyPattern.submissionKey) {
      // A concurrent retry won; its record shares these Cloudinary assets.
      const winner = await Model.findOne({ submissionKey });
      if (winner) return submissionResult(kind, await ensureApplicationPdf(kind, winner._id));
    }
    await fileService.cleanupCloud(uploaded.map((u) => u.result));
    throw err;
  }

  const withPdf = await ensureApplicationPdf(kind, app._id, { signatureBuffer });
  return submissionResult(kind, withPdf);
}

/** Creates File records for uploads inside the submission transaction. */
async function createFileRecords(uploaded, related, session) {
  if (!uploaded.length) return [];
  const docs = uploaded.map((u) => fileService.fileDoc(u.result, { related, protectedRecord: true }));
  const created = await File.create(docs, { session, ordered: true });
  return created.map((doc, i) => ({ ...uploaded[i], doc }));
}

/**
 * Access to an application's signed PDF: the owner, permitted staff, admins,
 * or an applicant holding a valid applicant token for this application.
 */
function canAccessApplication(req, kind, app, ownerUserId, staffPermissions) {
  const user = req.user;
  if (user) {
    // hasPermission passes SuperAdmin; Admin and Staff need an assigned permission.
    if (hasPermission(user, ...staffPermissions)) return true;
    if (ownerUserId && String(ownerUserId) === String(user._id)) return true;
  }
  const applicantToken = req.get('x-applicant-token');
  return Boolean(applicantToken) && tokens.verifyApplicantToken(applicantToken, kind, app._id);
}

async function pdfLink(req, kind, app, { download }) {
  if (app.pdf.status !== 'Generated' || !app.pdf.file) {
    throw new ApiError(409, 'PDF_NOT_READY', `The signed PDF is not available yet (status: ${app.pdf.status})`, { pdfStatus: app.pdf.status });
  }
  const file = await File.findById(app.pdf.file);
  if (!file || file.deletedAt) throw ApiError.notFound('Signed PDF not found');
  return fileAccess.issueLink(file, { req, actor: req.user || null, download, reason: `${kind}_application.pdf_accessed` });
}

async function retryPdf(kind, app) {
  if (app.pdf.status === 'Generated') return { pdfStatus: 'Generated' };
  const updated = await ensureApplicationPdf(kind, app._id);
  return { pdfStatus: updated.pdf.status, lastError: updated.pdf.status === 'Failed' ? 'PDF generation failed. Try again later.' : null };
}

module.exports = { TRANSITIONS, assertTransition, submissionResult, runSubmission, createFileRecords, canAccessApplication, pdfLink, retryPdf };
