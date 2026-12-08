// Generates, uploads and links the signed application PDF.
// Retry-safe: a lock in the application document prevents parallel runs, the
// Cloudinary public ID is fixed per application, and the File record is upserted.
// A Generated PDF is never regenerated, so the official record cannot change.
const { DonorApplication, RecipientApplication, Recipient, File } = require('../../models');
const { donorApplication: donorContract, recipientApplication: recipientContract, legal } = require('../../config/contracts');
const { formatAnswer } = require('../questionnaireService');
const { buildApplicationPdf } = require('./applicationPdf');
const fileService = require('../fileService');
const storage = require('../storageService');
const audit = require('../auditService');

const STALE_LOCK_MS = 5 * 60 * 1000;
const fmtDate = (d) => (d ? new Date(d).toLocaleDateString('en-PH', { timeZone: 'Asia/Manila', dateStyle: 'long' }) : '-');
const yesNo = (v) => (v ? 'Yes / Oo' : 'No / Hindi');

function consentBlock(contract, consent) {
  return {
    printedName: consent.printedName,
    statements: contract.consent.statements.map((s) => ({ en: s.en, tl: s.tl, accepted: consent[s.id] === true })),
  };
}

function questionnaireSections(contract, answers) {
  return contract.sections.map((section) => ({
    title: `${section.title.en} / ${section.title.tl}`,
    questions: section.questions
      .filter((q) => answers[section.id] && (answers[section.id][q.id] !== undefined || !q.showIf))
      .map((q) => ({
        en: q.en,
        tl: q.tl,
        answer: formatAnswer(q, answers[section.id][q.id], answers[section.id][`${q.id}Other`]),
      })),
  }));
}

function documentRows(files) {
  return files.length
    ? files.map((f, i) => ({ label: `Document ${i + 1} (${f.category})`, value: f.originalFilename }))
    : [{ label: 'Documents', value: 'None submitted' }];
}

async function donorModel(app) {
  const p = app.personal;
  const labDocs = await File.find({ _id: { $in: app.labDocuments } });
  return {
    applicationType: 'Donor',
    referenceNumber: app.referenceNumber,
    submittedAt: app.submittedAt,
    consentVersion: app.consent.version,
    termsVersion: legal.termsVersion,
    sections: [
      {
        title: 'Personal Information / Personal na Impormasyon',
        rows: [
          { label: 'Full Name', value: [p.firstName, p.middleName, p.lastName].filter(Boolean).join(' ') },
          { label: 'Date of Birth', value: fmtDate(p.dateOfBirth) },
          { label: 'Email Address', value: p.email || 'Not provided' },
          { label: 'Contact Number', value: p.contactNumber },
          { label: 'Residing outside Pasig City', value: yesNo(p.address.outsidePasig) },
          { label: 'Address', value: [p.address.houseNumber, p.address.street, p.address.barangay, p.address.district, p.address.city].filter(Boolean).join(', ') },
          { label: 'Donor Type', value: p.donorType },
        ],
      },
      {
        title: 'Child Information / Impormasyon ng Anak',
        rows: app.children.flatMap((c, i) => [
          { label: `Child ${i + 1} Name`, value: c.name },
          { label: 'Date of Birth', value: fmtDate(c.dateOfBirth) },
          { label: 'Sex', value: c.sex },
          { label: 'Birth Weight (kg)', value: c.birthWeightKg },
          { label: 'Age of Gestation (weeks)', value: c.gestationWeeks },
        ]),
      },
      ...questionnaireSections(donorContract, app.answers),
      { title: 'Uploaded Laboratory Documents', rows: documentRows(labDocs) },
    ],
    consent: consentBlock(donorContract, app.consent),
  };
}

async function recipientModel(app) {
  const g = app.guardian;
  const c = app.child;
  const docIds = [...app.supportingDocuments.prescription, ...app.supportingDocuments.clinicalAbstract, ...app.supportingDocuments.others];
  const docs = await File.find({ _id: { $in: docIds } });
  const answers = {
    feedingMedical: {
      feedingMethod: app.feedingMethod,
      feedingMethodOther: app.feedingMethodOther,
      motherProducingMilk: app.motherProducingMilk,
      hospitalAdmitted: app.hospitalAdmitted,
      hospitalName: app.hospitalName ?? undefined,
      healthcareRecommended: app.healthcareRecommended,
    },
    request: { reasons: app.reasons, reasonsOther: app.reasonOther, whenNeeded: app.whenNeeded },
  };
  return {
    applicationType: 'Recipient',
    referenceNumber: app.referenceNumber,
    submittedAt: app.submittedAt,
    consentVersion: app.consent.version,
    termsVersion: legal.termsVersion,
    sections: [
      {
        title: 'Parent / Guardian Information',
        rows: [
          { label: 'Full Name', value: [g.firstName, g.middleName, g.lastName].filter(Boolean).join(' ') },
          { label: 'Relationship to the Baby', value: g.relationship },
          { label: 'Contact Number', value: g.contactNumber },
          { label: 'Email Address', value: g.email || 'Not provided' },
          { label: 'Currently residing in Pasig City', value: yesNo(g.residesInPasig) },
          { label: 'Address', value: [g.houseNumber, g.street, g.barangay, g.district, g.city, g.province].filter(Boolean).join(', ') },
        ],
      },
      {
        title: 'Child Information / Impormasyon ng Sanggol',
        rows: [
          { label: "Child's Name", value: c.name },
          { label: 'Date of Birth', value: fmtDate(c.dateOfBirth) },
          { label: 'Sex', value: c.sex },
          { label: 'Birth Weight (kg)', value: c.birthWeightKg },
          { label: 'Age of Gestation at Birth (weeks)', value: c.gestationWeeks },
        ],
      },
      ...questionnaireSections(recipientContract, answers),
      { title: 'Supporting Documents', rows: documentRows(docs) },
    ],
    consent: consentBlock(recipientContract, app.consent),
  };
}

const KINDS = {
  donor: { Model: DonorApplication, build: donorModel },
  recipient: { Model: RecipientApplication, build: recipientModel },
};

/**
 * Makes sure the application has its signed PDF. Returns the application.
 * Never throws for generation failures: the state is recorded as Failed with
 * the error, and the caller can retry later.
 */
async function ensureApplicationPdf(kind, applicationId, { signatureBuffer } = {}) {
  const { Model, build } = KINDS[kind];
  const app = await Model.findOneAndUpdate(
    {
      _id: applicationId,
      $or: [
        { 'pdf.status': { $in: ['Pending', 'Failed'] } },
        { 'pdf.status': 'Generating', 'pdf.lockedAt': { $lt: new Date(Date.now() - STALE_LOCK_MS) } },
      ],
    },
    { $set: { 'pdf.status': 'Generating', 'pdf.lockedAt': new Date() }, $inc: { 'pdf.attempts': 1 } },
    { returnDocument: 'after' }
  );
  if (!app) return Model.findById(applicationId); // already generated or in progress

  try {
    let signaturePng = signatureBuffer;
    if (!signaturePng) {
      const sigFile = await File.findById(app.consent.signature);
      if (!sigFile) throw new Error('Signature file record is missing');
      signaturePng = await storage.downloadBuffer(sigFile);
    }
    const pdfBuffer = await buildApplicationPdf({ ...(await build(app)), signaturePng });

    const upload = await fileService.uploadToCloud(
      { buffer: pdfBuffer, mimetype: 'application/pdf', originalname: `${app.referenceNumber}.pdf` },
      'signed-pdf',
      { publicId: app.referenceNumber, overwrite: true }
    );
    const fileRecord = await File.findOneAndUpdate(
      { publicId: upload.publicId },
      { $set: fileService.fileDoc(upload, { related: { model: Model.modelName, id: app._id }, protectedRecord: true }) },
      { upsert: true, returnDocument: 'after' }
    );

    const updated = await Model.findOneAndUpdate(
      { _id: app._id, 'pdf.status': 'Generating' },
      { $set: { 'pdf.status': 'Generated', 'pdf.file': fileRecord._id, 'pdf.generatedAt': new Date(), 'pdf.lastError': null } },
      { returnDocument: 'after' }
    );
    if (kind === 'recipient') await Recipient.updateOne({ _id: app.recipient }, { $set: { signedPdf: fileRecord._id } });
    await audit.log({ action: `${kind}_application.pdf_generated`, entityType: Model.modelName, entityId: app._id });
    return updated;
  } catch (err) {
    console.error(`PDF generation failed for ${app.referenceNumber}:`, err.message);
    return Model.findOneAndUpdate(
      { _id: app._id },
      { $set: { 'pdf.status': 'Failed', 'pdf.lastError': String(err.message).slice(0, 500), 'pdf.lockedAt': null } },
      { returnDocument: 'after' }
    );
  }
}

module.exports = { ensureApplicationPdf };
