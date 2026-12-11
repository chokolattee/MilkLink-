// Phase 7: milk requests, approval, allocation, dispensing and delivery.
// MilkLink checks records and quantities; authorized staff make every decision.
const { Request, Recipient, RecipientApplication, Inventory, User, Counter, File } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { withTransaction } = require('../utils/transaction');
const { hasPermission } = require('../utils/permissions');
const rules = require('../utils/requestRules');
const audit = require('./auditService');
const notifications = require('./notificationService');
const fileService = require('./fileService');

const STAFF_PERMS = ['requests.manage', 'inventory.manage', 'delivery.manage'];
const isStaff = (user) => hasPermission(user, ...STAFF_PERMS);

const DOC_CATEGORY = {
  prescription: 'recipient-prescription',
  clinicalAbstract: 'recipient-clinical-abstract',
  others: 'recipient-supporting-document',
};

// ---------- helpers ----------

/** Released, unexpired bottles with unallocated milk. */
function availableFilter(now = new Date()) {
  return {
    unitType: 'Bottle',
    status: 'Released',
    $or: [{ expirationDate: null }, { expirationDate: { $gt: now } }],
    $expr: { $gt: ['$currentVolumeMl', '$allocatedVolumeMl'] },
  };
}

async function availableMl(session) {
  const [row] = await Inventory.aggregate([
    { $match: availableFilter() },
    { $group: { _id: null, ml: { $sum: { $subtract: ['$currentVolumeMl', '$allocatedVolumeMl'] } } } },
  ]).session(session || null);
  return row ? row.ml : 0;
}

function ageDays(dob, now = new Date()) {
  return dob ? Math.floor((now - new Date(dob)) / 86400000) : null;
}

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

// ---------- create / read ----------

async function create(req, input, idempotencyKey) {
  if (idempotencyKey) {
    const existing = await Request.findOne({ idempotencyKey });
    if (existing) return { request: existing, replayed: true };
  }
  const staff = hasPermission(req.user, 'requests.manage');
  const recipientId = staff && input.recipientId ? input.recipientId : req.user.recipient;
  if (!recipientId) throw ApiError.badRequest(staff ? 'recipientId is required' : 'No recipient profile is linked to this account');
  if (!staff && input.recipientId && String(input.recipientId) !== String(req.user.recipient)) throw ApiError.forbidden();

  const recipient = await Recipient.findById(recipientId);
  if (!recipient || recipient.archivedAt) throw ApiError.notFound('Recipient not found');
  if (recipient.status !== 'Active') throw ApiError.conflict('Only active recipients can request milk');
  // Families need a current assessment before asking; staff filing for a recipient
  // keep the existing flow, where the reviewer's validation blocks approval instead.
  if (!staff && !rules.assessmentCurrent(recipient.assessment)) {
    throw ApiError.conflict('A current milk assessment from the Human Milk Bank is required before requesting milk');
  }
  const open = await Request.exists({ recipient: recipient._id, status: { $nin: rules.CLOSED } });
  if (open) throw ApiError.conflict('This recipient already has an open request');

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
            requestedQuantityMl: input.requestedQuantityMl,
            willingToWait: input.willingToWait,
            patientSnapshot: {
              childName: recipient.child.name,
              dateOfBirth: recipient.child.dateOfBirth,
              ageDays: ageDays(recipient.child.dateOfBirth, now),
              weightKg: input.weightKg,
              gestationWeeks: recipient.child.gestationWeeks,
              diagnosis: input.diagnosis,
            },
            assessmentSnapshot: recipient.assessment
              ? {
                  assessedQuantityMl: recipient.assessment.assessedQuantityMl,
                  periodStart: recipient.assessment.periodStart,
                  periodEnd: recipient.assessment.periodEnd,
                  notes: recipient.assessment.notes,
                }
              : undefined,
            statusHistory: [{ to: 'Submitted', by: req.user._id, note: input.notes }],
            idempotencyKey: idempotencyKey || null,
          },
        ],
        { session }
      );
      await syncRecipient(created, session);
      await audit.log({ req, action: 'request.created', entityType: 'Request', entityId: created._id, details: { quantityMl: created.requestedQuantityMl, type: created.requestType }, session });
      return created;
    });
    await notifyRecipient(request, 'Milk request submitted', `Request ${request.requestNumber} was submitted and is waiting for staff review.`);
    return { request, replayed: false };
  } catch (err) {
    if (err && err.code === 11000 && err.keyPattern && err.keyPattern.idempotencyKey) {
      return { request: await Request.findOne({ idempotencyKey }), replayed: true };
    }
    throw err;
  }
}

async function list(req, query, pagination) {
  const filter = {};
  for (const k of ['status', 'requestType', 'recipient']) if (query[k]) filter[k] = query[k];
  if (query.courierMe === 'true') filter['dispensing.deliveryDetails.courier'] = req.user._id;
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
      requestedQuantityMl: 'requestedQuantityMl', approvedQuantityMl: 'approvedQuantityMl', status: 'status',
    },
    { requestDate: -1 }
  );
  return paginate(Request, filter, pagination, { sort, select: '-statusHistory -allocations -patientSnapshot.diagnosis' });
}

async function mine(user) {
  if (!user.recipient) return [];
  return Request.find({ recipient: user.recipient }).sort({ requestDate: -1 }).limit(50).select('-allocations -approval.reviewedBy -dispensing.dispensedBy');
}

async function get(req, id) {
  const { request, owner } = await load(req, id);
  await request.populate([
    { path: 'statusHistory.by approval.reviewedBy dispensing.dispensedBy dispensing.deliveryDetails.courier allocations.allocatedBy', select: 'fullName' },
    { path: 'allocations.inventory', select: 'inventoryCode bottleNumber expirationDate storageUnit facility' },
    { path: 'allocations.batch', select: 'batchNumber' },
    { path: 'documents.prescription documents.clinicalAbstract documents.others', select: 'originalFilename mimeType category' },
  ]);
  const json = request.toJSON();
  if (owner && !isStaff(req.user)) {
    // Families see their request, not internal stock details.
    delete json.allocations;
  }
  return json;
}

/** Reviewer's validation report, with the recipient's current assessment. */
async function validation(req, id) {
  const { request } = await load(req, id);
  const recipient = await Recipient.findById(request.recipient).select('assessment status');
  const report = rules.validateRequest({
    request,
    assessment: recipient && recipient.assessment,
    availableMl: await availableMl(),
    hasPrescription: request.documents.prescription.length > 0,
  });
  return { ...report, assessment: recipient && recipient.assessment, recipientStatus: recipient && recipient.status };
}

// ---------- recipient actions ----------

async function update(req, id, input) {
  const { request, owner } = await load(req, id);
  if (!owner && !hasPermission(req.user, 'requests.manage')) throw ApiError.forbidden();
  assertAction(request, 'resubmit');
  for (const k of ['requestType', 'facility', 'ward', 'requestedQuantityMl', 'willingToWait']) if (input[k] !== undefined) request[k] = input[k];
  if (input.weightKg !== undefined) request.patientSnapshot.weightKg = input.weightKg;
  if (input.diagnosis !== undefined) request.patientSnapshot.diagnosis = input.diagnosis;
  setStatus(request, 'Submitted', req.user._id, 'Corrected and resubmitted');
  await request.save();
  await syncRecipient(request);
  await audit.log({ req, action: 'request.resubmitted', entityType: 'Request', entityId: request._id });
  return request;
}

async function attachDocument(req, id, kind, file) {
  if (!file) throw ApiError.badRequest('Attach the document in the "file" field');
  const category = DOC_CATEGORY[kind];
  if (!category) throw ApiError.badRequest('kind must be prescription, clinicalAbstract or others');
  const { request, owner } = await load(req, id);
  if (!owner && !hasPermission(req.user, 'requests.manage')) throw ApiError.forbidden();
  if (rules.CLOSED.includes(request.status)) throw ApiError.conflict('This request is closed');
  if (request.documents[kind].length >= 5) throw ApiError.conflict('At most 5 files per document type');
  const doc = await fileService.createFile(file, category, { uploadedBy: req.user._id, related: { model: 'Request', id: request._id }, protectedRecord: true });
  request.documents[kind].push(doc._id);
  await request.save();
  await audit.log({ req, action: 'request.document_attached', entityType: 'Request', entityId: request._id, details: { kind } });
  return File.findById(doc._id);
}

// ---------- review ----------

async function review(req, id, { action, reason, approvedQuantityMl }) {
  const { request } = await load(req, id);
  assertAction(request, action);
  const before = request.status;

  if (action === 'startReview') setStatus(request, 'UnderReview', req.user._id);
  if (action === 'correction' || action === 'reject') {
    if (!reason) throw ApiError.badRequest('A reason is required');
    setStatus(request, action === 'reject' ? 'Rejected' : 'ForCorrection', req.user._id, reason);
    request.approval = { reviewedBy: req.user._id, reviewedAt: new Date(), decisionReason: reason };
  }
  if (action === 'approve') {
    const recipient = await Recipient.findById(request.recipient).select('assessment status');
    if (!recipient || recipient.status !== 'Active') throw ApiError.conflict('The recipient is not active');
    const report = rules.validateRequest({
      request,
      assessment: recipient.assessment,
      availableMl: await availableMl(),
      hasPrescription: request.documents.prescription.length > 0,
    });
    if (report.blocking.length) throw ApiError.conflict(report.blocking.join('; '));
    const qty = approvedQuantityMl || request.requestedQuantityMl;
    const decision = rules.decideApproval({
      approvedQuantityMl: qty,
      assessedQuantityMl: recipient.assessment.assessedQuantityMl,
      availableMl: report.availableMl,
      willingToWait: request.willingToWait,
    });
    if (decision.error) throw ApiError.conflict(decision.error);
    // Assessment is retrieved again at approval time.
    request.assessmentSnapshot = {
      assessedQuantityMl: recipient.assessment.assessedQuantityMl,
      periodStart: recipient.assessment.periodStart,
      periodEnd: recipient.assessment.periodEnd,
      notes: recipient.assessment.notes,
    };
    request.approvedQuantityMl = qty;
    request.approval = { reviewedBy: req.user._id, reviewedAt: new Date(), decisionReason: reason, approvedQuantityMl: qty };
    setStatus(request, decision.status, req.user._id, reason);
  }

  await request.save();
  await syncRecipient(request);
  await audit.log({ req, action: `request.${action}`, entityType: 'Request', entityId: request._id, details: { from: before, to: request.status } });
  const messages = {
    UnderReview: 'Your milk request is being reviewed.',
    ForCorrection: 'Your milk request needs correction. Open MilkLink for details.',
    Rejected: 'Your milk request was not approved. Open MilkLink for details.',
    Approved: 'Your milk request was approved. We will tell you when it is ready.',
    WaitingForMilkAvailability: 'Your milk request was approved and is waiting for available milk.',
  };
  await notifyRecipient(request, 'Milk request update', messages[request.status]);
  return request;
}

/** Waiting requests move to Approved when enough released milk is available. */
async function recheck(req, id) {
  const { request } = await load(req, id);
  assertAction(request, 'recheck');
  const ml = await availableMl();
  if (ml < request.approvedQuantityMl) throw ApiError.conflict(`Still only ${ml} mL available`);
  setStatus(request, 'Approved', req.user._id, 'Milk is now available');
  await request.save();
  await syncRecipient(request);
  await audit.log({ req, action: 'request.recheck', entityType: 'Request', entityId: request._id });
  await notifyRecipient(request, 'Milk request update', 'Milk is now available for your request.');
  return request;
}

// ---------- allocation ----------

async function suggestion(req, id) {
  const { request } = await load(req, id);
  const bottles = await Inventory.find(availableFilter()).select('inventoryCode currentVolumeMl allocatedVolumeMl expirationDate facility storageUnit batch').limit(500);
  const already = request.allocations.reduce((s, a) => s + a.quantityMl, 0);
  const { plan, shortMl } = rules.suggestAllocation(
    bottles.map((b) => ({ id: String(b._id), availableMl: b.currentVolumeMl - b.allocatedVolumeMl, expirationDate: b.expirationDate })),
    Math.max(0, (request.approvedQuantityMl || 0) - already)
  );
  const byId = Object.fromEntries(bottles.map((b) => [String(b._id), b]));
  return {
    plan: plan.map((p) => ({ ...p, bottle: byId[p.inventoryId] })),
    shortMl,
    bottles: bottles.map((b) => ({ ...b.toJSON(), availableMl: b.currentVolumeMl - b.allocatedVolumeMl })),
  };
}

async function allocate(req, id, { items }) {
  return withTransaction(async (session) => {
    const { request } = await load(req, id, session);
    assertAction(request, 'allocate');
    const docs = await Inventory.find({ _id: { $in: items.map((i) => i.inventoryId) } }).session(session);
    const byId = Object.fromEntries(docs.map((d) => [String(d._id), d]));
    const now = new Date();
    const checked = items.map((i) => {
      const d = byId[String(i.inventoryId)];
      if (!d) return { code: String(i.inventoryId), ok: false, reason: 'not found', quantityMl: i.quantityMl, availableMl: 0 };
      let reason = null;
      if (d.unitType !== 'Bottle' || d.status !== 'Released') reason = 'only released pasteurized bottles can be allocated';
      else if (d.expirationDate && d.expirationDate <= now) reason = 'expired';
      return { code: d.inventoryCode, ok: !reason, reason, quantityMl: i.quantityMl, availableMl: d.currentVolumeMl - d.allocatedVolumeMl };
    });
    if (new Set(items.map((i) => String(i.inventoryId))).size !== items.length) throw ApiError.badRequest('A bottle is listed twice');
    const errors = rules.allocationErrors(checked, request.approvedQuantityMl);
    if (errors.length) throw ApiError.conflict(errors.join('; '));

    for (const i of items) {
      const d = byId[String(i.inventoryId)];
      // Conditional update guards against two staff allocating the same milk at once.
      const res = await Inventory.updateOne(
        { _id: d._id, status: 'Released', $expr: { $gte: [{ $subtract: ['$currentVolumeMl', '$allocatedVolumeMl'] }, i.quantityMl] } },
        {
          $inc: { allocatedVolumeMl: i.quantityMl },
          $push: { movements: { type: 'Allocation', by: req.user._id, quantityMl: i.quantityMl, relatedRequest: request._id, remarks: `Allocated to ${request.requestNumber}` } },
        },
        { session }
      );
      if (res.modifiedCount !== 1) throw ApiError.conflict(`${d.inventoryCode} no longer has enough milk`);
      request.allocations.push({ inventory: d._id, batch: d.batch, quantityMl: i.quantityMl, allocatedBy: req.user._id });
    }
    setStatus(request, 'ForPreparation', req.user._id);
    await request.save({ session });
    await syncRecipient(request, session);
    await audit.log({ req, action: 'request.allocated', entityType: 'Request', entityId: request._id, details: { items: items.length }, session });
    return request;
  });
}

async function releaseAllocations(req, request, session, remarks) {
  for (const a of request.allocations) {
    await Inventory.updateOne(
      { _id: a.inventory },
      {
        $inc: { allocatedVolumeMl: -a.quantityMl },
        $push: { movements: { type: 'Allocation', by: req.user._id, quantityMl: -a.quantityMl, relatedRequest: request._id, remarks } },
      },
      { session }
    );
  }
  request.allocations = [];
}

async function deallocate(req, id, reason) {
  return withTransaction(async (session) => {
    const { request } = await load(req, id, session);
    assertAction(request, 'deallocate');
    await releaseAllocations(req, request, session, `Allocation released: ${reason}`);
    setStatus(request, 'Approved', req.user._id, reason);
    await request.save({ session });
    await syncRecipient(request, session);
    await audit.log({ req, action: 'request.deallocated', entityType: 'Request', entityId: request._id, details: { reason }, session });
    return request;
  });
}

// ---------- dispensing and delivery ----------

async function prepare(req, id) {
  const { request } = await load(req, id);
  assertAction(request, 'prepare');
  setStatus(request, 'ReadyForRelease', req.user._id);
  await request.save();
  await syncRecipient(request);
  await audit.log({ req, action: 'request.prepared', entityType: 'Request', entityId: request._id });
  await notifyRecipient(request, 'Milk ready', 'Your milk is prepared and ready for release.');
  return request;
}

/** Milk leaves the bank: allocated volumes are deducted from the bottles. */
async function dispense(req, id, input) {
  let courier = null;
  if (input.method === 'Delivery' && input.courierId) {
    courier = await User.findById(input.courierId);
    if (!courier || courier.accountStatus !== 'Active' || !hasPermission(courier, 'delivery.manage')) throw ApiError.badRequest('Choose active staff with delivery permission');
  }
  return withTransaction(async (session) => {
    const { request } = await load(req, id, session);
    assertAction(request, 'dispense');
    let total = 0;
    for (const a of request.allocations) {
      const res = await Inventory.updateOne(
        { _id: a.inventory, allocatedVolumeMl: { $gte: a.quantityMl }, currentVolumeMl: { $gte: a.quantityMl } },
        {
          $inc: { allocatedVolumeMl: -a.quantityMl, currentVolumeMl: -a.quantityMl },
          $push: { movements: { type: 'Dispense', by: req.user._id, quantityMl: a.quantityMl, relatedRequest: request._id, remarks: `Dispensed for ${request.requestNumber} (${input.method})` } },
        },
        { session }
      );
      if (res.modifiedCount !== 1) throw ApiError.conflict('Allocated milk is no longer in stock; release and re-allocate');
      total += a.quantityMl;
    }
    if (total <= 0) throw ApiError.conflict('Nothing is allocated');
    request.dispensing = {
      dispensedQuantityMl: total,
      releaseDate: new Date(),
      receivingPerson: input.receivingPerson,
      dispensedBy: req.user._id,
      method: input.method,
      deliveryDetails: input.method === 'Delivery' ? { address: input.address, courier: courier ? courier._id : null } : {},
    };
    setStatus(request, 'ForPickupOrDelivery', req.user._id, input.remarks);
    await request.save({ session });
    await syncRecipient(request, session);
    await audit.log({ req, action: 'request.dispensed', entityType: 'Request', entityId: request._id, details: { quantityMl: total, method: input.method }, session });
    return request;
  }).then(async (request) => {
    await notifyRecipient(request, 'Milk released', input.method === 'Delivery' ? 'Your milk is out for delivery.' : 'Your milk is ready for pickup.');
    if (courier) {
      await notifications.notify(courier._id, {
        type: 'request.delivery',
        title: 'New delivery',
        body: `Request ${request.requestNumber} is assigned to you for delivery.`,
        link: { entityType: 'Request', entityId: request._id },
        dedupeKey: `request-delivery:${request._id}`,
      });
    }
    return request;
  });
}

/**
 * Completes the hand-over. For inpatient requests the receiving ward staff
 * acknowledgment (e.g. at PCGH) is required.
 */
async function complete(req, id, input) {
  const { request } = await load(req, id);
  assertAction(request, 'complete');
  const now = new Date();
  const d = request.dispensing;
  if (d.method === 'Pickup' && !(input.receivingPerson || d.receivingPerson)) throw ApiError.badRequest('Enter the name of the person who received the milk');
  if (request.requestType === 'Inpatient' && !input.acknowledgedBy) throw ApiError.badRequest('Inpatient deliveries need the receiving ward staff acknowledgment');
  if (input.receivingPerson) d.receivingPerson = input.receivingPerson;
  // deliveryDetails is a nested path, so it always exists on the document.
  if (d.method === 'Delivery') d.deliveryDetails.deliveredAt = now;
  d.deliveryDetails.acknowledgedBy = input.acknowledgedBy || d.receivingPerson;
  d.deliveryDetails.acknowledgedAt = now;
  d.completedAt = now;
  setStatus(request, 'Completed', req.user._id, input.remarks);
  await request.save();
  await syncRecipient(request);
  await audit.log({ req, action: 'request.completed', entityType: 'Request', entityId: request._id });
  await notifyRecipient(request, 'Milk request completed', 'Your milk request is complete. Thank you.');
  return request;
}

async function cancel(req, id, reason) {
  return withTransaction(async (session) => {
    const { request, owner } = await load(req, id, session);
    assertAction(request, 'cancel');
    if (owner && !isStaff(req.user) && !['Submitted', 'UnderReview', 'ForCorrection', 'WaitingForMilkAvailability', 'Approved'].includes(request.status)) {
      throw ApiError.conflict('Your milk is already being prepared. Please contact the milk bank.');
    }
    if (request.allocations.length) await releaseAllocations(req, request, session, `Request cancelled: ${reason}`);
    setStatus(request, 'Cancelled', req.user._id, reason);
    await request.save({ session });
    await syncRecipient(request, session);
    await audit.log({ req, action: 'request.cancelled', entityType: 'Request', entityId: request._id, details: { reason }, session });
    return request;
  });
}

async function couriers() {
  return User.find({ accountStatus: 'Active', $or: [{ role: 'Staff', permissions: 'delivery.manage' }, { role: { $in: ['Admin', 'SuperAdmin'] } }] })
    .select('fullName role')
    .sort({ fullName: 1 })
    .limit(200);
}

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
    // Enough released milk now for the assessed quantity; otherwise the family may choose to wait.
    sufficient: a ? available >= a.assessedQuantityMl : false,
  };
}

module.exports = {
  create, list, mine, get, validation, update, attachDocument, review, recheck,
  suggestion, allocate, deallocate, prepare, dispense, complete, cancel, couriers, stock, eligibility,
};
