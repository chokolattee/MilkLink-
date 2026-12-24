// Milk requests, processed the TCHMB way: submission -> admin review ->
// reservation of volume from approved Stage D batches -> dispensing -> signed
// hand-over. MilkLink checks records and stock; authorized admins make every decision.
const { Request, Recipient, RecipientApplication, MilkBatch, File, Counter } = require('../models');
const inventory = require('./inventoryService');
const donationStages = require('./donationStageService');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { withTransaction } = require('../utils/transaction');
const { hasPermission } = require('../utils/permissions');
const rules = require('../utils/requestRules');
const audit = require('./auditService');
const notifications = require('./notificationService');
const fileService = require('./fileService');
const storage = require('./storageService');
const { buildDispensingPdf } = require('./pdf/dispensingPdf');

const STAFF_PERMS = ['requests:view', 'dispensing:view', 'request-history:view'];
const isStaff = (user) => hasPermission(user, ...STAFF_PERMS);
// Reserve, dispense, hand-over and cancel. Each route also checks its exact action.
const isAdmin = (user) => hasPermission(user, 'dispensing:assign', 'dispensing:edit', 'requests:reject');

const DOC_CATEGORY = {
  prescription: 'recipient-prescription',
  clinicalAbstract: 'recipient-clinical-abstract',
  others: 'recipient-supporting-document',
};

// ---------- helpers ----------

/** Stage D (approved) batches, unexpired, with unreserved volume. */
const availableFilter = (now = new Date()) => inventory.dispensableBatchFilter(now);

async function availableMl(session) {
  return inventory.dispensableMl(session);
}

function ageDays(dob, now = new Date()) {
  return dob ? Math.floor((now - new Date(dob)) / 86400000) : null;
}

const reservedMl = (request) => request.allocations.reduce((s, a) => s + a.quantityMl, 0);

async function notifyRecipient(request, title, body) {
  const r = await Recipient.findById(request.recipient).select('user');
  if (r && r.user) {
    await notifications.notify(r.user, {
      type: 'request.updated',
      title,
      body,
      link: { entityType: 'Request', entityId: request._id },
      dedupeKey: `request:${request._id}:${request.status}:${request.statusHistory.length}`,
    });
  }
}

/** Admins (and staff who manage requests) who process milk requests. */
async function notifyAdmins(request, title, body, key) {
  const ids = await notifications.staffWith('requests.manage');
  await notifications.notifyMany(ids, {
    type: 'request.admin',
    title,
    body,
    link: { entityType: 'Request', entityId: request._id },
    dedupeKey: `request-admin:${request._id}:${key}`,
  });
}

function setStatus(request, to, by, note) {
  request.statusHistory.push({ from: request.status, to, by, note });
  request.status = to;
}

async function syncRecipient(request, session) {
  await Recipient.updateOne({ _id: request.recipient }, { $set: { latestRequest: request._id, latestRequestStatus: request.status } }, { session });
}

async function load(req, id, session) {
  const q = Request.findById(id);
  if (session) q.session(session);
  const request = await q;
  if (!request) throw ApiError.notFound('Request not found');
  const owner = req.user.recipient && String(req.user.recipient) === String(request.recipient);
  if (!owner && !isStaff(req.user)) throw ApiError.notFound('Request not found');
  return { request, owner };
}

function assertAction(request, action) {
  const err = rules.actionError(action, request.status);
  if (err) throw ApiError.conflict(err);
}

function assertAdmin(user) {
  if (!isAdmin(user)) throw ApiError.forbidden('You do not have permission to do this');
}

// ---------- submission / read ----------

async function create(req, input, idempotencyKey) {
  if (idempotencyKey) {
    const existing = await Request.findOne({ idempotencyKey });
    if (existing) return { request: existing, replayed: true };
  }
  const staff = hasPermission(req.user, 'requests:create');
  const recipientId = staff && input.recipientId ? input.recipientId : req.user.recipient;
  if (!recipientId) throw ApiError.badRequest(staff ? 'Choose a registered recipient' : 'No recipient profile is linked to this account');
  if (!staff && input.recipientId && String(input.recipientId) !== String(req.user.recipient)) throw ApiError.forbidden();

  // Registered recipients only: an existing, active record with a current assessment.
  const recipient = await Recipient.findById(recipientId);
  if (!recipient || recipient.archivedAt) throw ApiError.notFound('Recipient not found');
  if (recipient.status !== 'Active') throw ApiError.conflict('Only active, registered recipients can request milk');
  if (!rules.assessmentCurrent(recipient.assessment)) {
    throw ApiError.conflict('A current milk assessment from the Human Milk Bank is required before requesting milk');
  }
  const open = await Request.exists({ recipient: recipient._id, status: { $nin: rules.CLOSED } });
  if (open) throw ApiError.conflict('This recipient already has an open request');

  const total = rules.totalVolume(input.dailyVolumeMl, input.durationDays);
  if (!total) throw ApiError.badRequest('Enter the daily volume and the number of days');

  const now = new Date();
  try {
    const request = await withTransaction(async (session) => {
      const [created] = await Request.create(
        [
          {
            requestNumber: await Counter.next('RQ', session),
            recipient: recipient._id,
            recipientName: recipient.guardianFullName,
            childName: recipient.child.name,
            requestType: input.requestType,
            facility: input.facility,
            ward: input.ward,
            dailyVolumeMl: input.dailyVolumeMl,
            durationDays: input.durationDays,
            requestedQuantityMl: total,
            requestDate: now,
            requestedBy: req.user._id,
            status: 'Pending',
            patientSnapshot: {
              childName: recipient.child.name,
              dateOfBirth: recipient.child.dateOfBirth,
              ageDays: ageDays(recipient.child.dateOfBirth, now),
              weightKg: input.weightKg,
              gestationWeeks: recipient.child.gestationWeeks,
              diagnosis: input.diagnosis,
            },
            assessmentSnapshot: snapshotOf(recipient.assessment),
            statusHistory: [{ to: 'Pending', by: req.user._id, note: input.notes }],
            idempotencyKey: idempotencyKey || null,
          },
        ],
        { session }
      );
      await syncRecipient(created, session);
      await audit.log({ req, action: 'request.created', entityType: 'Request', entityId: created._id, details: { quantityMl: total, dailyVolumeMl: input.dailyVolumeMl, durationDays: input.durationDays }, session });
      return created;
    });
    await notifyRecipient(request, 'Milk request submitted', `Request ${request.requestNumber} was submitted and is waiting for milk bank review.`);
    await notifyAdmins(request, 'New milk request', `${request.requestNumber}: ${request.childName}, ${request.requestedQuantityMl} mL over ${request.durationDays} day(s).`, 'created');
    return { request, replayed: false };
  } catch (err) {
    if (err && err.code === 11000 && err.keyPattern && err.keyPattern.idempotencyKey) {
      return { request: await Request.findOne({ idempotencyKey }), replayed: true };
    }
    throw err;
  }
}

const SNAPSHOT_FIELDS = [
  'assessedQuantityMl', 'volume', 'volumeUnit', 'frequency', 'frequencyOther', 'feedingsPerDay', 'dailyVolumeMl', 'durationDays',
  'periodStart', 'periodEnd', 'notes',
];

/** Copy of the recipient's assessment, kept on the request for review. */
function snapshotOf(assessment) {
  const a = assessment && typeof assessment.toObject === 'function' ? assessment.toObject() : assessment || {};
  return Object.fromEntries(SNAPSHOT_FIELDS.filter((k) => a[k] != null).map((k) => [k, a[k]]));
}

/**
 * Creates the Pending milk request for an application that is being approved,
 * inside the approval transaction. Uses the assessment just saved on the
 * recipient and copies the application's documents. Returns the existing
 * request when one was already generated for this application.
 */
async function createFromApplication({ req, app, recipient, session }) {
  const existing = await Request.findOne({ application: app._id }).session(session);
  if (existing) return { request: existing, created: false };
  const a = recipient.assessment;
  const { dailyVolumeMl, totalMl } = rules.assessmentTotals(a);
  if (!dailyVolumeMl || !totalMl) throw ApiError.badRequest('The assessment does not give a daily volume and number of days');
  const now = new Date();
  const docs = app.supportingDocuments || {};
  const ids = (list) => (list || []).map((d) => (d && d._id ? d._id : d));
  const [created] = await Request.create(
    [
      {
        requestNumber: await Counter.next('RQ', session),
        recipient: recipient._id,
        application: app._id,
        recipientName: recipient.guardianFullName,
        childName: recipient.child.name,
        requestType: app.hospitalAdmitted ? 'Inpatient' : 'Outpatient',
        facility: app.hospitalAdmitted ? app.hospitalName || undefined : undefined,
        dailyVolumeMl,
        durationDays: a.durationDays,
        requestedQuantityMl: totalMl,
        requestDate: now,
        requestedBy: req.user._id,
        status: 'Pending',
        patientSnapshot: {
          childName: recipient.child.name,
          dateOfBirth: recipient.child.dateOfBirth,
          ageDays: ageDays(recipient.child.dateOfBirth, now),
          gestationWeeks: recipient.child.gestationWeeks,
        },
        documents: { prescription: ids(docs.prescription), clinicalAbstract: ids(docs.clinicalAbstract), others: ids(docs.others) },
        assessmentSnapshot: snapshotOf(a),
        statusHistory: [{ to: 'Pending', by: req.user._id, note: `Created from approved application ${app.referenceNumber}` }],
      },
    ],
    { session }
  );
  await syncRecipient(created, session);
  await audit.log({ req, action: 'request.created', entityType: 'Request', entityId: created._id, details: { quantityMl: totalMl, application: app.referenceNumber }, session });
  return { request: created, created: true };
}

/** Notifications for a generated request; call after the transaction commits. */
async function announceGenerated(request) {
  await notifyRecipient(request, 'Milk request created', `Request ${request.requestNumber} was created from your approved application and is waiting for milk bank review.`);
  await notifyAdmins(request, 'New milk request', `${request.requestNumber}: ${request.childName}, ${request.requestedQuantityMl} mL over ${request.durationDays} day(s), from an approved application.`, 'created');
}

async function list(req, query, pagination) {
  const filter = {};
  for (const k of ['status', 'requestType', 'recipient']) if (query[k]) filter[k] = query[k];
  const rx = searchRegex(query.q);
  if (rx) filter.$or = [{ requestNumber: rx }, { recipientName: rx }, { childName: rx }];
  if (query.facility) filter.facility = searchRegex(query.facility);
  if (query.from || query.to) {
    filter.requestDate = {};
    if (query.from) filter.requestDate.$gte = query.from;
    if (query.to) filter.requestDate.$lte = query.to;
  }
  const sort = sortFrom(
    query.sort,
    {
      requestNumber: 'requestNumber', requestDate: 'requestDate', recipientName: 'recipientName', childName: 'childName', requestType: 'requestType',
      dailyVolumeMl: 'dailyVolumeMl', durationDays: 'durationDays', requestedQuantityMl: 'requestedQuantityMl', status: 'status',
    },
    { requestDate: -1 }
  );
  // Allocations keep only batch and batchNumber in the list, so staff can print
  // batch QR labels from it; volumes stay on the request page.
  return paginate(Request, filter, pagination, {
    sort,
    select:
      '-statusHistory -patientSnapshot.diagnosis -allocations.storageUnit ' +
      '-allocations.expirationDate -allocations.quantityMl -allocations.allocatedBy -allocations.allocatedAt',
  });
}

async function mine(user) {
  if (!user.recipient) return [];
  return Request.find({ recipient: user.recipient }).sort({ requestDate: -1 }).limit(50).select('-allocations -reservation.reservedBy -dispensing.dispensedBy');
}

async function get(req, id) {
  const { request, owner } = await load(req, id);
  await request.populate([
    { path: 'statusHistory.by requestedBy reservation.reservedBy dispensing.dispensedBy handover.recordedBy cancellation.canceledBy allocations.allocatedBy', select: 'fullName' },
    { path: 'documents.prescription documents.clinicalAbstract documents.others handover.confirmationPdf', select: 'originalFilename mimeType category' },
  ]);
  const json = request.toJSON();
  if (owner && !isStaff(req.user)) {
    // Families see their request and their confirmation, not internal stock details.
    delete json.allocations;
  }
  return json;
}

/**
 * Everything an admin reviews before reserving: recipient and child, the
 * recipient's current milk assessment (Recipient.assessment, recorded by the
 * milk bank after registration), documents, and notes on what is missing.
 */
async function review(req, id) {
  const { request } = await load(req, id);
  const recipient = await Recipient.findById(request.recipient)
    .select('recipientCode status assessment child guardian')
    .populate('assessment.assessedBy', 'fullName');
  const application = await RecipientApplication.findOne({ recipient: request.recipient, status: 'Approved' })
    .sort({ submittedAt: -1 })
    .select('referenceNumber hospitalAdmitted hospitalName');
  const available = await availableMl();
  return {
    recipient,
    assessment: recipient ? recipient.assessment : null,
    assessmentCurrent: rules.assessmentCurrent(recipient && recipient.assessment),
    applicationReference: application ? application.referenceNumber : null,
    availableMl: available,
    shortMl: Math.max(0, request.requestedQuantityMl - available),
    notes: rules.reviewNotes({
      request,
      assessment: recipient && recipient.assessment,
      availableMl: available,
      hasPrescription: request.documents.prescription.length > 0,
      hasClinicalAbstract: request.documents.clinicalAbstract.length > 0,
    }),
  };
}

async function attachDocument(req, id, kind, file) {
  if (!file) throw ApiError.badRequest('Attach the document in the "file" field');
  const category = DOC_CATEGORY[kind];
  if (!category) throw ApiError.badRequest('kind must be prescription, clinicalAbstract or others');
  const { request, owner } = await load(req, id);
  if (!owner && !hasPermission(req.user, 'requests:create', 'requests:review')) throw ApiError.forbidden();
  if (request.status !== 'Pending') throw ApiError.conflict('Documents can only be added while the request is Pending');
  if (request.documents[kind].length >= 5) throw ApiError.conflict('At most 5 files per document type');
  const doc = await fileService.createFile(file, category, { uploadedBy: req.user._id, related: { model: 'Request', id: request._id }, protectedRecord: true });
  request.documents[kind].push(doc._id);
  await request.save();
  await audit.log({ req, action: 'request.document_attached', entityType: 'Request', entityId: request._id, details: { kind } });
  return File.findById(doc._id);
}

// ---------- availability and reservation ----------

/** Approved Stage D batches with unreserved volume, fridge and expiry, earliest expiry first. */
async function availability(req, id) {
  const { request } = await load(req, id);
  const batches = await MilkBatch.find(availableFilter())
    .select('batchNumber availableVolumeMl totalVolumeMl donationCount expiration facility storageUnit')
    .sort({ 'expiration.expirationDate': 1, batchNumber: 1 })
    .limit(500);
  const totalMl = batches.reduce((s, b) => s + b.availableVolumeMl, 0);
  return {
    requestedQuantityMl: request.requestedQuantityMl,
    dailyVolumeMl: request.dailyVolumeMl,
    durationDays: request.durationDays,
    availableMl: totalMl,
    shortMl: Math.max(0, request.requestedQuantityMl - totalMl),
    batches: batches.map((b) => ({
      batchId: String(b._id),
      batchNumber: b.batchNumber,
      availableMl: b.availableVolumeMl,
      totalVolumeMl: b.totalVolumeMl,
      donationCount: b.donationCount,
      expirationDate: b.expiration && b.expiration.expirationDate,
      facility: b.facility,
      storageUnit: b.storageUnit,
    })),
  };
}

/**
 * Reserves volume from approved Stage D batches for a Pending request.
 * All-or-nothing: each batch's volume is claimed with a conditional $inc
 * (availableVolumeMl >= quantity) inside one transaction, so two admins can
 * never reserve the same milk and a short selection reserves nothing.
 */
async function reserve(req, id, { allocations, remarks }) {
  assertAdmin(req.user);
  if (new Set(allocations.map((a) => String(a.batchId))).size !== allocations.length) throw ApiError.badRequest('A batch is selected twice');
  const request = await withTransaction(async (session) => {
    const { request: r } = await load(req, id, session);
    assertAction(r, 'reserve');
    // Lazy require: recipientService already depends on this module.
    await require('./recipientService').assertRequirementsComplete(r.recipient, session);
    const docs = await MilkBatch.find({ _id: { $in: allocations.map((a) => a.batchId) } }).session(session);
    const byId = Object.fromEntries(docs.map((d) => [String(d._id), d]));
    const now = new Date();
    const checked = allocations.map((a) => {
      const b = byId[String(a.batchId)];
      const problem = rules.batchProblem(b, a.quantityMl, now);
      return { code: b ? b.batchNumber : String(a.batchId), volumeMl: a.quantityMl, ok: !problem, reason: problem };
    });
    const { errors, selectedMl } = rules.reservationCheck(checked, r.requestedQuantityMl);
    if (errors.length) throw ApiError.conflict(errors.join('; '));

    for (const a of allocations) {
      const b = byId[String(a.batchId)];
      const res = await MilkBatch.updateOne(
        { ...availableFilter(now), _id: b._id, availableVolumeMl: { $gte: a.quantityMl } },
        { $inc: { availableVolumeMl: -a.quantityMl, reservedVolumeMl: a.quantityMl } },
        { session }
      );
      if (res.modifiedCount !== 1) throw ApiError.conflict(`${b.batchNumber} no longer has ${a.quantityMl} mL free. Refresh and choose again.`);
      r.allocations.push({
        batch: b._id,
        batchNumber: b.batchNumber,
        storageUnit: b.storageUnit,
        expirationDate: b.expiration && b.expiration.expirationDate,
        quantityMl: a.quantityMl,
        allocatedBy: req.user._id,
        allocatedAt: now,
      });
      await audit.log({ req, action: 'batch.volume_reserved', entityType: 'MilkBatch', entityId: b._id, details: { batchNumber: b.batchNumber, requestNumber: r.requestNumber, quantityMl: a.quantityMl }, session });
    }
    r.reservation = { reservedBy: req.user._id, reservedAt: now, reservedQuantityMl: selectedMl };
    setStatus(r, 'Reserved', req.user._id, remarks);
    await r.save({ session });
    await syncRecipient(r, session);
    await audit.log({ req, action: 'request.reserved', entityType: 'Request', entityId: r._id, details: { batches: allocations.length, quantityMl: selectedMl }, session });
    return r;
  });
  await notifyRecipient(request, 'Milk reserved', `Milk for request ${request.requestNumber} is reserved. The milk bank will tell you when to receive it.`);
  await notifyAdmins(request, 'Milk reserved', `${request.requestNumber}: ${request.reservation.reservedQuantityMl} mL reserved from ${request.allocations.length} batch(es).`, 'reserved');
  return request;
}

/** Returns reserved volume to the batches it came from (cancel, or release of a smaller dispensed quantity). */
async function releaseReserved(allocations, session) {
  for (const a of allocations) {
    if (!(a.quantityMl > 0)) continue;
    await MilkBatch.updateOne({ _id: a.batch, reservedVolumeMl: { $gte: a.quantityMl } }, { $inc: { reservedVolumeMl: -a.quantityMl, availableVolumeMl: a.quantityMl } }, { session });
  }
}

// ---------- dispensing and hand-over ----------

/**
 * Records the release of reserved milk. Every reserved batch must still be
 * approved and unexpired; reserved volume moves to dispensed in one
 * transaction, and a batch with nothing left marks its donations Depleted.
 */
async function dispense(req, id, input) {
  assertAdmin(req.user);
  return withTransaction(async (session) => {
    const { request } = await load(req, id, session);
    assertAction(request, 'dispense');
    await require('./recipientService').assertRequirementsComplete(request.recipient, session);
    if (request.dispensing && request.dispensing.releaseDate) throw ApiError.conflict('This request was already dispensed');
    const reserved = reservedMl(request);
    if (!request.allocations.length) throw ApiError.conflict('No milk is reserved for this request');
    if (input.dispensedQuantityMl > reserved) throw ApiError.conflict(`Released quantity cannot exceed the reserved ${reserved} mL`);

    const releasedAt = input.releasedAt || new Date();
    const ids = request.allocations.map((a) => a.batch);
    // Expired or no-longer-approved milk is never dispensed, even if reserved earlier.
    const now = new Date();
    const batches = await MilkBatch.find({ _id: { $in: ids } }).select('batchNumber status stage expiration donations').session(session);
    const bad = batches.filter((b) => b.status !== 'Approved' || b.stage !== 'PasteurizedForDispensing' || (b.expiration && b.expiration.expirationDate && b.expiration.expirationDate <= now));
    if (bad.length || batches.length !== new Set(ids.map(String)).size) {
      throw ApiError.conflict(`${bad.map((b) => b.batchNumber).join(', ') || 'A reserved batch'} is expired or no longer approved. Cancel this reservation and reserve unexpired milk.`);
    }
    // Dispensed volume is taken from the allocations in order; any reserved
    // volume not dispensed goes back to its batch as available.
    let left = input.dispensedQuantityMl;
    for (const a of request.allocations) {
      const take = Math.min(a.quantityMl, Math.max(0, left));
      left = Math.round((left - take) * 100) / 100;
      const res = await MilkBatch.updateOne(
        { _id: a.batch, reservedVolumeMl: { $gte: a.quantityMl } },
        { $inc: { reservedVolumeMl: -a.quantityMl, dispensedVolumeMl: take, availableVolumeMl: Math.round((a.quantityMl - take) * 100) / 100 } },
        { session }
      );
      if (res.modifiedCount !== 1) throw ApiError.conflict(`The reservation on ${a.batchNumber} no longer matches. Cancel and reserve again.`);
      a.dispensedMl = take;
      await audit.log({ req, action: 'batch.volume_dispensed', entityType: 'MilkBatch', entityId: a.batch, details: { batchNumber: a.batchNumber, requestNumber: request.requestNumber, quantityMl: take }, session });
    }
    // A batch with nothing left: its donations are Depleted (fully dispensed).
    const emptied = await MilkBatch.find({ _id: { $in: ids }, availableVolumeMl: 0, reservedVolumeMl: 0 }).select('_id batchNumber donations').session(session);
    for (const b of emptied) {
      await donationStages.closeInventory(b.donations, 'Depleted', req.user._id, `Batch ${b.batchNumber} fully dispensed`, session, b._id);
    }

    request.dispensing = {
      dispensedQuantityMl: input.dispensedQuantityMl,
      releaseDate: releasedAt,
      dispensedBy: req.user._id,
      method: input.method,
      remarks: input.remarks,
    };
    request.statusHistory.push({ from: 'Reserved', to: 'Reserved', by: req.user._id, note: `Dispensed ${input.dispensedQuantityMl} mL (${input.method})` });
    await request.save({ session });
    await audit.log({ req, action: 'request.dispensed', entityType: 'Request', entityId: request._id, details: { quantityMl: input.dispensedQuantityMl, method: input.method }, session });
    return request;
  });
}

/**
 * Signed hand-over. The signature is a new upload made for this hand-over
 * only. It is stored first; the confirmation PDF is generated and stored next;
 * only then is the request marked Done.
 */
async function handover(req, id, input, signatureFile) {
  assertAdmin(req.user);
  if (!signatureFile) throw ApiError.badRequest('The signature of the person receiving the milk is required', [{ field: 'signature', message: 'Ask the recipient to sign' }]);
  fileService.assertAllowed(signatureFile, 'signature', 'signature');

  const { request } = await load(req, id);
  assertAction(request, 'handover');
  if (!request.dispensing || !request.dispensing.releaseDate) throw ApiError.conflict('Record the dispensing first');
  if (input.quantityReceivedMl > request.dispensing.dispensedQuantityMl) {
    throw ApiError.badRequest(`Received quantity cannot exceed the released ${request.dispensing.dispensedQuantityMl} mL`);
  }

  const handedOverAt = input.handedOverAt || new Date();
  const uploaded = [];
  try {
    const signature = await fileService.createFile(
      signatureFile,
      'signature',
      { uploadedBy: req.user._id, related: { model: 'Request', id: request._id }, protectedRecord: true },
      { field: 'signature' }
    );
    uploaded.push(signature);

    const recipient = await Recipient.findById(request.recipient).select('recipientCode');
    await request.populate('dispensing.dispensedBy', 'fullName');
    const pdfBuffer = await buildDispensingPdf({
      requestNumber: request.requestNumber,
      recipientCode: recipient && recipient.recipientCode,
      recipientName: request.recipientName,
      childName: request.childName,
      requestType: request.requestType,
      facility: request.facility,
      ward: request.ward,
      requestedQuantityMl: request.requestedQuantityMl,
      dispensedQuantityMl: request.dispensing.dispensedQuantityMl,
      quantityReceivedMl: input.quantityReceivedMl,
      method: request.dispensing.method,
      batches: request.allocations.map((a) => ({ batchNumber: a.batchNumber, storageUnit: a.storageUnit, quantityMl: a.dispensedMl != null ? a.dispensedMl : a.quantityMl, expirationDate: a.expirationDate })),
      dispensedAt: request.dispensing.releaseDate,
      releasedBy: request.dispensing.dispensedBy && request.dispensing.dispensedBy.fullName,
      receivedByName: input.receivedByName,
      relationship: input.relationship,
      handedOverAt,
      signaturePng: signatureFile.buffer,
    });
    const pdf = await fileService.createFile(
      { buffer: pdfBuffer, size: pdfBuffer.length, mimetype: 'application/pdf', originalname: `dispensing-${request.requestNumber}.pdf` },
      'signed-pdf',
      { uploadedBy: req.user._id, related: { model: 'Request', id: request._id }, protectedRecord: true }
    );
    uploaded.push(pdf);

    // Claim the request only if it is still Reserved and not handed over yet.
    const saved = await Request.findOneAndUpdate(
      { _id: request._id, status: 'Reserved', 'handover.signature': null },
      {
        $set: {
          status: 'Done',
          handover: {
            receivedByName: input.receivedByName,
            relationship: input.relationship,
            quantityReceivedMl: input.quantityReceivedMl,
            handedOverAt,
            signature: signature._id,
            confirmationPdf: pdf._id,
            recordedBy: req.user._id,
          },
        },
        $push: { statusHistory: { from: 'Reserved', to: 'Done', by: req.user._id, note: input.remarks || `Received by ${input.receivedByName}` } },
      },
      { returnDocument: 'after', runValidators: true }
    );
    if (!saved) throw ApiError.conflict('This request was already handed over or canceled');
    await syncRecipient(saved);
    await audit.log({ req, action: 'request.handed_over', entityType: 'Request', entityId: saved._id, details: { quantityMl: input.quantityReceivedMl, receivedBy: input.receivedByName } });
    await notifyRecipient(saved, 'Milk received', `Request ${saved.requestNumber} is complete. Your dispensing confirmation is in MilkLink.`);
    return saved;
  } catch (err) {
    // Nothing was marked Done: remove the files made for this attempt.
    for (const f of uploaded) {
      await storage.destroy(f).catch(() => {});
      await File.deleteOne({ _id: f._id }).catch(() => {});
    }
    throw err;
  }
}

// ---------- cancellation ----------

/** Admin cancels with a reason. Reserved, undispensed volume goes back to its Stage D batch; dispensed volume stays dispensed. */
async function cancel(req, id, reason) {
  assertAdmin(req.user);
  const request = await withTransaction(async (session) => {
    const { request: r } = await load(req, id, session);
    assertAction(r, 'cancel');
    const dispensed = Boolean(r.dispensing && r.dispensing.releaseDate);
    if (r.allocations.length && !dispensed) await releaseReserved(r.allocations, session);
    const now = new Date();
    r.cancellation = { reason, canceledBy: req.user._id, canceledAt: now };
    setStatus(r, 'Canceled', req.user._id, reason);
    await r.save({ session });
    await syncRecipient(r, session);
    await audit.log({ req, action: 'request.canceled', entityType: 'Request', entityId: r._id, details: { reason }, session });
    return r;
  });
  await notifyRecipient(request, 'Milk request canceled', `Request ${request.requestNumber} was canceled. Reason: ${reason}`);
  await notifyAdmins(request, 'Milk request canceled', `${request.requestNumber} was canceled. Reason: ${reason}`, 'canceled');
  return request;
}

// ---------- recipient-facing summaries ----------

async function stock() {
  return { availableMl: await availableMl() };
}

/**
 * What the signed-in recipient needs before requesting milk: whether they may
 * request now (and why not), their current assessment, any open request, and
 * how much released milk is available. Read-only; create() repeats every check.
 */
async function eligibility(user) {
  const recipient = user.recipient ? await Recipient.findById(user.recipient).select('recipientCode status archivedAt assessment child guardian') : null;
  if (!recipient || recipient.archivedAt) throw ApiError.notFound('No recipient profile is linked to this account');
  const [open, available, app] = await Promise.all([
    Request.findOne({ recipient: recipient._id, status: { $nin: rules.CLOSED } }).select('requestNumber status requestedQuantityMl requestDate'),
    availableMl(),
    // The approved registration supplies form defaults (hospital admission).
    RecipientApplication.findOne({ recipient: recipient._id, status: 'Approved' })
      .sort({ submittedAt: -1 })
      .select('referenceNumber hospitalAdmitted hospitalName whenNeeded'),
  ]);
  const reasons = [];
  if (recipient.status !== 'Active') reasons.push('Your recipient registration is not active yet');
  if (!rules.assessmentCurrent(recipient.assessment)) reasons.push('You need a current milk assessment from the Human Milk Bank');
  if (open) reasons.push(`You already have an open request (${open.requestNumber})`);
  const a = recipient.assessment;
  return {
    canRequest: reasons.length === 0,
    reasons,
    recipient: {
      recipientCode: recipient.recipientCode,
      status: recipient.status,
      child: recipient.child,
      guardian: recipient.guardian,
    },
    assessment: a
      ? { assessedQuantityMl: a.assessedQuantityMl, periodStart: a.periodStart, periodEnd: a.periodEnd, current: rules.assessmentCurrent(a) }
      : null,
    openRequest: open,
    availableMl: available,
    // Defaults for the request form; the family can still change them.
    prefill: {
      requestType: app && app.hospitalAdmitted ? 'Inpatient' : 'Outpatient',
      facility: (app && app.hospitalAdmitted && app.hospitalName) || null,
      requestedQuantityMl: a ? a.assessedQuantityMl : null,
      applicationReference: app ? app.referenceNumber : null,
    },
    sufficient: a ? available >= a.assessedQuantityMl : false,
  };
}

module.exports = {
  create, list, mine, get, review, attachDocument, availability, reserve, dispense, handover, cancel, stock, eligibility,
  availableFilter, createFromApplication, announceGenerated, snapshotOf,
};
