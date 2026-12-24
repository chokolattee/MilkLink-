// Phase 10: operational reports. Every report is read-only, limited to the
// caller's permissions and assigned outposts/facilities, and capped at MAX_ROWS.
const { statuses } = require('../config/contracts');
const { Donor, DonorApplication, Recipient, RecipientApplication, Donation, MilkBatch, Request, Schedule, User, AuditLog } = require('../models');
const ApiError = require('../utils/ApiError');
const { applyScope } = require('../utils/scope');
const { REPORTS, MAX_ROWS, canRunReport, resolveRange, percent } = require('../utils/reportRules');
const env = require('../config/env');
const workflow = require('../utils/workflowRules');

const col = (key, label, type = 'text') => ({ key, label, type });
const fullName = (p) => (p ? [p.firstName, p.middleName, p.lastName].filter(Boolean).join(' ') : '');
const sum = (rows, key) => rows.reduce((s, r) => s + (Number(r[key]) || 0), 0);
const countBy = (rows, key) => rows.reduce((m, r) => ({ ...m, [r[key] || 'Unspecified']: (m[r[key] || 'Unspecified'] || 0) + 1 }), {});
const countSummary = (label, counts) => Object.entries(counts).map(([k, v]) => ({ label: `${label}: ${k}`, value: v }));

// Status values each report's status filter accepts.
const STATUS_SETS = {
  'donor-registration': statuses.eligibilityStatuses,
  'donor-eligibility': statuses.eligibilityStatuses,
  'donor-screening': statuses.labResults,
  'recipient-registration': statuses.recipientStatuses,
  'recipient-application': statuses.applicationStatuses,
  'donation-collection': statuses.donationStages,
  inventory: statuses.milkStages,
  laboratory: statuses.labResults,
  pasteurization: statuses.batchStatuses,
  batch: statuses.batchStatuses,
  'milk-request': statuses.requestStatuses,
  delivery: statuses.requestStatuses,
};

/** Turns the human-readable filters (codes, usernames) into database ids. */
async function resolveRefs(filters) {
  const out = {};
  if (filters.donor) {
    const d = await Donor.findOne({ donorCode: filters.donor }).select('_id').lean();
    if (!d) throw ApiError.notFound(`No donor with code ${filters.donor}`);
    out.donorId = d._id;
  }
  if (filters.recipient) {
    const r = await Recipient.findOne({ recipientCode: filters.recipient }).select('_id').lean();
    if (!r) throw ApiError.notFound(`No recipient with code ${filters.recipient}`);
    out.recipientId = r._id;
  }
  if (filters.staff) {
    const u = await User.findOne({ username: filters.staff.toLowerCase() }).select('_id').lean();
    if (!u) throw ApiError.notFound(`No staff account with username ${filters.staff}`);
    out.staffId = u._id;
  }
  if (filters.batch) {
    const b = await MilkBatch.findOne({ batchNumber: filters.batch }).select('_id').lean();
    if (!b) throw ApiError.notFound(`No batch with number ${filters.batch}`);
    out.batchId = b._id;
  }
  return out;
}

const between = (range) => ({ $gte: range.from, $lte: range.to });

const STAGE_LABELS = {
  RawAwaitingDonorScreening: 'A. Raw milk awaiting donor screening',
  RawForPasteurization: 'B. Raw milk for pasteurization',
  PasteurizedAwaitingCulture: 'C. Pasteurized milk awaiting culturing results',
  PasteurizedForDispensing: 'D. Pasteurized milk for dispensing',
};

const builders = {
  async 'donor-registration'({ range, f }) {
    const q = { applicationDate: between(range) };
    if (f.status) q.eligibilityStatus = f.status;
    const docs = await Donor.find(q).sort({ applicationDate: 1 }).limit(MAX_ROWS).lean();
    const rows = docs.map((d) => ({
      donorCode: d.donorCode,
      name: fullName(d),
      donorType: d.donorType,
      barangay: d.address && d.address.barangay,
      city: d.address && d.address.city,
      applicationDate: d.applicationDate,
      eligibilityStatus: d.eligibilityStatus,
      verificationStatus: d.verificationStatus,
      accountStatus: d.accountStatus,
    }));
    return {
      columns: [
        col('donorCode', 'Donor code'),
        col('name', 'Name'),
        col('donorType', 'Donor type'),
        col('barangay', 'Barangay'),
        col('city', 'City'),
        col('applicationDate', 'Registered', 'date'),
        col('eligibilityStatus', 'Eligibility'),
        col('verificationStatus', 'Verification'),
        col('accountStatus', 'Account'),
      ],
      rows,
      summary: [{ label: 'Donors registered', value: rows.length }, ...countSummary('Type', countBy(rows, 'donorType'))],
    };
  },

  async 'donor-eligibility'({ range, f }) {
    const q = { applicationDate: between(range) };
    if (f.status) q.eligibilityStatus = f.status;
    const docs = await Donor.find(q).sort({ eligibilityStatus: 1, lastName: 1 }).limit(MAX_ROWS).populate('eligibilityDecidedBy', 'fullName').lean();
    // Donor screening progress: whether blood screening results are recorded yet.
    const screened = new Set(
      (await DonorApplication.distinct('donor', { donor: { $in: docs.map((d) => d._id) }, 'screeningResults.0': { $exists: true } })).map(String)
    );
    const now = new Date();
    const rows = docs.map((d) => {
      const postpartum = workflow.postpartumEligibility(d.children, env.policies.donorPostpartumEligibilityMonths, now);
      return {
        donorCode: d.donorCode,
        name: fullName(d),
        donorType: d.donorType,
        postpartumStatus: postpartum.unknown ? 'No date recorded' : postpartum.eligible ? 'Within period' : 'Past period',
        eligibleUntil: postpartum.eligibleUntil,
        screeningProgress: workflow.donorStage(d.eligibilityStatus, screened.has(String(d._id))),
        eligibilityStatus: d.eligibilityStatus,
        remarks: d.eligibilityNotes || '',
        decidedBy: d.eligibilityDecidedBy ? d.eligibilityDecidedBy.fullName : '',
        decidedAt: d.eligibilityDecidedAt,
        verificationStatus: d.verificationStatus,
        applicationDate: d.applicationDate,
      };
    });
    return {
      columns: [
        col('donorCode', 'Donor code'),
        col('name', 'Name'),
        col('donorType', 'Donor type'),
        col('postpartumStatus', 'Postpartum eligibility'),
        col('eligibleUntil', 'Eligible until', 'date'),
        col('screeningProgress', 'Screening progress'),
        col('eligibilityStatus', 'Screening decision'),
        col('remarks', 'Remarks'),
        col('decidedBy', 'Assessed by'),
        col('decidedAt', 'Assessment date', 'date'),
        col('verificationStatus', 'Verification'),
        col('applicationDate', 'Registered', 'date'),
      ],
      rows,
      summary: [
        { label: 'Donors', value: rows.length },
        ...countSummary('Decision', countBy(rows, 'eligibilityStatus')),
        ...countSummary('Postpartum', countBy(rows, 'postpartumStatus')),
      ],
    };
  },

  async 'donor-screening'({ range, f, refs }) {
    const match = { 'screeningResults.date': between(range) };
    if (refs.donorId) match.donor = refs.donorId;
    const apps = await DonorApplication.find(match)
      .select('referenceNumber donor screeningResults')
      .populate('donor', 'donorCode firstName middleName lastName')
      .limit(MAX_ROWS)
      .lean();
    const rows = [];
    for (const a of apps) {
      for (const s of a.screeningResults || []) {
        if (s.date < range.from || s.date > range.to) continue;
        if (f.status && s.result !== f.status) continue;
        rows.push({
          referenceNumber: a.referenceNumber,
          donorCode: a.donor && a.donor.donorCode,
          name: fullName(a.donor),
          test: s.test,
          result: s.result,
          date: s.date,
        });
      }
    }
    rows.sort((x, y) => new Date(x.date) - new Date(y.date));
    return {
      columns: [
        col('referenceNumber', 'Application'),
        col('donorCode', 'Donor code'),
        col('name', 'Name'),
        col('test', 'Test'),
        col('result', 'Result'),
        col('date', 'Test date', 'date'),
      ],
      rows: rows.slice(0, MAX_ROWS),
      summary: [{ label: 'Results recorded', value: rows.length }, ...countSummary('Result', countBy(rows, 'result'))],
    };
  },

  async 'recipient-registration'({ range, f }) {
    const q = { registrationDate: between(range) };
    if (f.status) q.status = f.status;
    const docs = await Recipient.find(q).sort({ registrationDate: 1 }).limit(MAX_ROWS).lean();
    const rows = docs.map((r) => ({
      recipientCode: r.recipientCode,
      guardian: fullName(r.guardian),
      childName: r.child && r.child.name,
      sex: r.child && r.child.sex,
      city: r.guardian && (r.guardian.city || (r.guardian.residesInPasig ? 'Pasig City' : '')),
      registrationDate: r.registrationDate,
      status: r.status,
      accountStatus: r.accountStatus,
    }));
    return {
      columns: [
        col('recipientCode', 'Recipient code'),
        col('guardian', 'Parent or guardian'),
        col('childName', 'Child'),
        col('sex', 'Sex'),
        col('city', 'City'),
        col('registrationDate', 'Registered', 'date'),
        col('status', 'Status'),
        col('accountStatus', 'Account'),
      ],
      rows,
      summary: [{ label: 'Recipients registered', value: rows.length }, ...countSummary('Status', countBy(rows, 'status'))],
    };
  },

  async 'recipient-application'({ range, f, refs }) {
    const q = { submittedAt: between(range) };
    if (f.status) q.status = f.status;
    if (refs.recipientId) q.recipient = refs.recipientId;
    const docs = await RecipientApplication.find(q)
      .select('referenceNumber recipient submittedAt status reviewedAt isFirstTime requirements.clinicalAbstract.status requirements.prescription.status requirements.counseling.status')
      .populate('recipient', 'recipientCode child.name')
      .sort({ submittedAt: 1 })
      .limit(MAX_ROWS)
      .lean();
    // Applications from before requirements were tracked have none recorded.
    const reqStatus = (a, k) => (a.requirements && a.requirements[k] ? a.requirements[k].status : 'Not tracked');
    const rows = docs.map((a) => {
      const docsComplete = a.isFirstTime === false || ['clinicalAbstract', 'prescription', 'counseling'].every((k) => reqStatus(a, k) === 'Verified');
      return {
        referenceNumber: a.referenceNumber,
        recipientCode: a.recipient && a.recipient.recipientCode,
        childName: a.recipient && a.recipient.child && a.recipient.child.name,
        firstTime: a.isFirstTime === false ? 'Returning' : 'First-time',
        clinicalAbstract: reqStatus(a, 'clinicalAbstract'),
        prescription: reqStatus(a, 'prescription'),
        counseling: reqStatus(a, 'counseling'),
        documents: docsComplete ? 'Complete' : 'Incomplete',
        submittedAt: a.submittedAt,
        status: a.status,
        reviewedAt: a.reviewedAt,
      };
    });
    return {
      columns: [
        col('referenceNumber', 'Reference'),
        col('recipientCode', 'Recipient code'),
        col('childName', 'Child'),
        col('firstTime', 'Recipient type'),
        col('clinicalAbstract', 'Clinical Abstract'),
        col('prescription', 'Prescription'),
        col('counseling', 'Counseling'),
        col('documents', 'Document verification'),
        col('submittedAt', 'Submitted', 'datetime'),
        col('status', 'Status'),
        col('reviewedAt', 'Reviewed', 'datetime'),
      ],
      rows,
      summary: [
        { label: 'Applications', value: rows.length },
        ...countSummary('Status', countBy(rows, 'status')),
        ...countSummary('Documents', countBy(rows, 'documents')),
      ],
    };
  },

  async 'donation-collection'({ range, f, refs, user }) {
    const q = { collectionDate: between(range) };
    if (f.outpost) q.collectionOutpost = f.outpost;
    if (f.status) q.donationStage = f.status;
    if (refs.donorId) q.donor = refs.donorId;
    if (refs.staffId) q['collectionDetails.recordedBy'] = refs.staffId;
    applyScope(q, user, 'outpost', 'collectionOutpost');
    const docs = await Donation.find(q)
      .select('-stageHistory')
      .populate('batch', 'batchNumber')
      .populate('donor', 'donorCode firstName middleName lastName')
      .populate('collectionDetails.recordedBy', 'fullName')
      .sort({ collectionDate: 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((d) => ({
      donationCode: d.donationCode,
      donorCode: d.donor && d.donor.donorCode,
      donorName: fullName(d.donor),
      collectionDate: d.collectionDate,
      outpost: d.collectionOutpost,
      // Total donated volume per donation, as entered, and in mL.
      totalVolume: `${d.totalVolume} ${d.volumeUnit}`,
      totalVolumeMl: d.totalVolumeMl,
      donationStage: d.donationStage,
      batchNumber: d.batch && d.batch.batchNumber,
      recordedBy: d.collectionDetails && d.collectionDetails.recordedBy && d.collectionDetails.recordedBy.fullName,
    }));
    const pickupFilter = { status: 'Requested', createdAt: between(range) };
    if (refs.donorId) pickupFilter.donor = refs.donorId;
    if (f.outpost) pickupFilter.outpost = f.outpost;
    applyScope(pickupFilter, user, 'outpost', 'outpost');
    const pendingPickups = await Schedule.countDocuments(pickupFilter);
    return {
      columns: [
        col('donationCode', 'Donation'),
        col('donorCode', 'Donor code'),
        col('donorName', 'Donor'),
        col('collectionDate', 'Collected', 'date'),
        col('outpost', 'Outpost'),
        col('totalVolume', 'Total donated volume'),
        col('totalVolumeMl', 'Total volume (mL)', 'number'),
        col('donationStage', 'Donation stage'),
        col('batchNumber', 'Batch'),
        col('recordedBy', 'Recorded by'),
      ],
      rows,
      // The total collected volume summary was removed at the milk bank's request.
      summary: [
        { label: 'Donations', value: rows.length },
        { label: 'Pending pickup requests', value: pendingPickups },
        ...countSummary('Stage', countBy(rows, 'donationStage')),
      ],
    };
  },

  async outpost({ range, f, user }) {
    const match = { collectionDate: between(range) };
    if (f.outpost) match.collectionOutpost = f.outpost;
    applyScope(match, user, 'outpost', 'collectionOutpost');
    const groups = await Donation.aggregate([
      { $match: match },
      {
        $group: {
          _id: { $ifNull: ['$collectionOutpost', 'Unspecified'] },
          donations: { $sum: 1 },
          volumeMl: { $sum: '$totalVolumeMl' },
          donors: { $addToSet: '$donor' },
        },
      },
      { $project: { outpost: '$_id', donations: 1, volumeMl: 1, donors: { $size: '$donors' } } },
      { $sort: { volumeMl: -1 } },
    ]);
    const rows = groups.map(({ _id, ...g }) => g);
    return {
      columns: [
        col('outpost', 'Outpost'),
        col('donations', 'Donations', 'number'),
        col('donors', 'Donors', 'number'),
        col('volumeMl', 'Volume (mL)', 'number'),
      ],
      rows,
      summary: [
        { label: 'Outposts', value: rows.length },
        { label: 'Donations', value: sum(rows, 'donations') },
      ],
    };
  },

  async inventory({ range, f, refs, user }) {
    // Donation inventory records in stock, grouped by Stage A-D. Each donation
    // counts once by its actual collected volume; batch volume is not added.
    const q = { storageDate: between(range), inventoryState: 'InStock' };
    if (f.facility) q.facility = f.facility;
    if (f.status) q.milkStage = f.status;
    if (refs.batchId) q.batch = refs.batchId;
    applyScope(q, user, 'facility', 'facility');
    const docs = await Donation.find(q)
      .select('donationCode donor batch facility storageUnit milkStage inventoryState totalVolumeMl storageDate rawExpirationDate')
      .populate('batch', 'batchNumber expiration')
      .populate('donor', 'donorCode')
      .sort({ storageDate: 1 })
      .limit(MAX_ROWS)
      .lean();
    const now = new Date();
    const rows = docs.map((i) => {
      const exp = i.batch && i.batch.expiration && i.batch.expiration.expirationDate ? i.batch.expiration.expirationDate : i.rawExpirationDate;
      const life = workflow.shelfLife(exp, env.policies.nearExpiryDays, now);
      return {
        donationCode: i.donationCode,
        donorCode: i.donor && i.donor.donorCode,
        batchNumber: i.batch && i.batch.batchNumber,
        facility: i.facility,
        storageUnit: i.storageUnit,
        stage: STAGE_LABELS[i.milkStage],
        totalVolumeMl: i.totalVolumeMl,
        storageDate: i.storageDate,
        expirationDate: exp || null,
        shelfLife: life.state === 'NoDate' ? '' : life.state === 'Expired' ? 'Expired' : `${life.daysRemaining} day(s)${life.state === 'NearExpiration' ? ' (near expiration)' : ''}`,
      };
    });
    const byStage = Object.fromEntries(statuses.milkStages.map((s) => [STAGE_LABELS[s], 0]));
    for (const r of rows) if (r.stage in byStage) byStage[r.stage] += r.totalVolumeMl || 0;
    return {
      columns: [
        col('donationCode', 'Donation'),
        col('donorCode', 'Donor reference'),
        col('batchNumber', 'Batch'),
        col('facility', 'Facility'),
        col('storageUnit', 'Fridge'),
        col('stage', 'Stage'),
        col('totalVolumeMl', 'Collected volume (mL)', 'number'),
        col('storageDate', 'Stored', 'date'),
        col('expirationDate', 'Expires', 'date'),
        col('shelfLife', 'Remaining shelf life'),
      ],
      rows,
      summary: [
        { label: 'Donations', value: rows.length },
        ...Object.entries(byStage).map(([k, v]) => ({ label: `${k} (mL)`, value: v })),
        { label: 'Expired', value: rows.filter((r) => r.shelfLife === 'Expired').length },
        { label: 'Near expiration', value: rows.filter((r) => r.shelfLife.includes('near expiration')).length },
      ],
    };
  },

  async laboratory({ range, f, refs }) {
    const q = { createdAt: between(range) };
    if (refs.batchId) q._id = refs.batchId;
    if (f.status) q.labStatus = f.status;
    const docs = await MilkBatch.find(q).select('-statusHistory').sort({ createdAt: 1 }).limit(MAX_ROWS).lean();
    const step = (b, k) => (b.processing && b.processing[k]) || {};
    const rows = docs.map((b) => ({
      batchNumber: b.batchNumber,
      preResult: step(b, 'prePasteurization').result,
      preDate: step(b, 'prePasteurization').date,
      postResult: step(b, 'postPasteurization').result,
      postDate: step(b, 'postPasteurization').date,
      labStatus: b.labStatus,
      status: b.status,
    }));
    return {
      columns: [
        col('batchNumber', 'Batch'),
        col('preResult', 'Pre-pasteurization result'),
        col('preDate', 'Pre test date', 'date'),
        col('postResult', 'Post-pasteurization result'),
        col('postDate', 'Post test date', 'date'),
        col('labStatus', 'Lab status'),
        col('status', 'Batch status'),
      ],
      rows,
      summary: [{ label: 'Batches', value: rows.length }, ...countSummary('Lab', countBy(rows, 'labStatus'))],
    };
  },

  async pasteurization({ range, f, refs }) {
    const q = { createdAt: between(range) };
    if (refs.batchId) q._id = refs.batchId;
    if (f.status) q.status = f.status;
    const docs = await MilkBatch.find(q).select('-statusHistory').sort({ createdAt: 1 }).limit(MAX_ROWS).lean();
    const step = (b, k) => (b.processing && b.processing[k]) || {};
    const rows = docs.map((b) => ({
      batchNumber: b.batchNumber,
      donationCount: (b.donations || []).length,
      totalVolumeMl: b.totalVolumeMl,
      pasteurizationStatus: step(b, 'pasteurization').status,
      pasteurizationDate: step(b, 'pasteurization').date,
      coolingStatus: step(b, 'cooling').status,
      coolingDate: step(b, 'cooling').date,
      status: b.status,
    }));
    return {
      columns: [
        col('batchNumber', 'Batch'),
        col('donationCount', 'Donations', 'number'),
        col('totalVolumeMl', 'Volume (mL)', 'number'),
        col('pasteurizationStatus', 'Pasteurization'),
        col('pasteurizationDate', 'Pasteurized', 'date'),
        col('coolingStatus', 'Cooling'),
        col('coolingDate', 'Cooled', 'date'),
        col('status', 'Batch status'),
      ],
      rows,
      summary: [
        { label: 'Batches', value: rows.length },
        { label: 'Donations', value: sum(rows, 'donationCount') },
        { label: 'Volume (mL)', value: sum(rows, 'totalVolumeMl') },
      ],
    };
  },

  async batch({ range, f, refs }) {
    const q = { createdAt: between(range) };
    if (refs.batchId) q._id = refs.batchId;
    if (f.status) q.status = f.status;
    if (refs.staffId) q.$or = [{ createdBy: refs.staffId }, { assignedStaff: refs.staffId }];
    const docs = await MilkBatch.find(q)
      .select('-statusHistory')
      .populate('processing.finalApproval.approvedBy', 'fullName')
      .populate('donors', 'donorCode')
      .sort({ createdAt: 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((b) => {
      const fa = (b.processing && b.processing.finalApproval) || {};
      return {
        batchNumber: b.batchNumber,
        createdAt: b.createdAt,
        donations: (b.donations || []).length,
        donorReferences: (b.donors || []).map((d) => d.donorCode).join(', '),
        totalVolumeMl: b.totalVolumeMl,
        dispensedVolumeMl: b.dispensedVolumeMl || 0,
        status: b.status,
        stage: b.stage ? STAGE_LABELS[b.stage] : 'Rejected',
        approvalStatus: b.approvalStatus,
        approvedBy: fa.approvedBy && fa.approvedBy.fullName,
        approvedAt: fa.approvedAt,
        shelfLifeMonths: b.expiration && b.expiration.shelfLifeMonths,
        expirationDate: b.expiration && b.expiration.expirationDate,
      };
    });
    return {
      columns: [
        col('batchNumber', 'Batch'),
        col('createdAt', 'Created', 'date'),
        col('donations', 'Donations', 'number'),
        col('donorReferences', 'Donor references'),
        col('totalVolumeMl', 'Volume (mL)', 'number'),
        col('dispensedVolumeMl', 'Dispensed (mL)', 'number'),
        col('stage', 'Processing stage'),
        col('status', 'Status'),
        col('approvalStatus', 'Approval'),
        col('approvedBy', 'Decided by'),
        col('approvedAt', 'Decided', 'date'),
        col('shelfLifeMonths', 'Shelf life (months)', 'number'),
        col('expirationDate', 'Expires', 'date'),
      ],
      rows,
      summary: [{ label: 'Batches', value: rows.length }, ...countSummary('Status', countBy(rows, 'status'))],
    };
  },

  async 'milk-request'({ range, f, refs, user }) {
    const q = { requestDate: between(range) };
    if (f.facility) q.facility = f.facility;
    if (f.status) q.status = f.status;
    if (refs.recipientId) q.recipient = refs.recipientId;
    applyScope(q, user, 'facility', 'facility');
    const docs = await Request.find(q)
      .select('requestNumber recipientName childName requestType facility ward requestedQuantityMl reservation.reservedQuantityMl dispensing.dispensedQuantityMl status requestDate')
      .sort({ requestDate: 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((r) => ({
      requestNumber: r.requestNumber,
      recipientName: r.recipientName,
      childName: r.childName,
      requestType: r.requestType,
      facility: r.facility,
      ward: r.ward,
      requestedMl: r.requestedQuantityMl,
      reservedMl: r.reservation && r.reservation.reservedQuantityMl,
      dispensedMl: r.dispensing && r.dispensing.dispensedQuantityMl,
      status: r.status,
      requestDate: r.requestDate,
    }));
    return {
      columns: [
        col('requestNumber', 'Request'),
        col('recipientName', 'Recipient'),
        col('childName', 'Child'),
        col('requestType', 'Type'),
        col('facility', 'Facility'),
        col('ward', 'Ward'),
        col('requestedMl', 'Requested (mL)', 'number'),
        col('reservedMl', 'Reserved (mL)', 'number'),
        col('dispensedMl', 'Dispensed (mL)', 'number'),
        col('status', 'Status'),
        col('requestDate', 'Requested', 'date'),
      ],
      rows,
      summary: [{ label: 'Requests', value: rows.length }, ...countSummary('Status', countBy(rows, 'status'))],
    };
  },

  async 'inpatient-outpatient'({ range, f, user }) {
    const match = { requestDate: between(range) };
    if (f.facility) match.facility = f.facility;
    applyScope(match, user, 'facility', 'facility');
    const groups = await Request.aggregate([
      { $match: match },
      {
        $group: {
          _id: '$requestType',
          requests: { $sum: 1 },
          completed: { $sum: { $cond: [{ $eq: ['$status', 'Done'] }, 1, 0] } },
          requestedMl: { $sum: '$requestedQuantityMl' },
          reservedMl: { $sum: { $ifNull: ['$reservation.reservedQuantityMl', 0] } },
          dispensedMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } },
        },
      },
      { $sort: { _id: 1 } },
    ]);
    const rows = groups.map((g) => ({
      requestType: g._id,
      requests: g.requests,
      completed: g.completed,
      requestedMl: g.requestedMl,
      reservedMl: g.reservedMl,
      dispensedMl: g.dispensedMl,
      fulfilment: percent(g.dispensedMl, g.reservedMl),
    }));
    return {
      columns: [
        col('requestType', 'Type'),
        col('requests', 'Requests', 'number'),
        col('completed', 'Done', 'number'),
        col('requestedMl', 'Requested (mL)', 'number'),
        col('reservedMl', 'Reserved (mL)', 'number'),
        col('dispensedMl', 'Dispensed (mL)', 'number'),
        col('fulfilment', 'Dispensed of reserved', 'percent'),
      ],
      rows,
      summary: [{ label: 'Requests', value: sum(rows, 'requests') }],
    };
  },

  async 'requested-approved-dispensed'({ range, f, refs, user }) {
    const match = { requestDate: between(range) };
    if (f.facility) match.facility = f.facility;
    if (refs.recipientId) match.recipient = refs.recipientId;
    applyScope(match, user, 'facility', 'facility');
    const groups = await Request.aggregate([
      { $match: match },
      {
        $group: {
          _id: { $dateToString: { format: '%Y-%m', date: '$requestDate', timezone: 'Asia/Manila' } },
          requests: { $sum: 1 },
          requestedMl: { $sum: '$requestedQuantityMl' },
          reservedMl: { $sum: { $ifNull: ['$reservation.reservedQuantityMl', 0] } },
          dispensedMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } },
        },
      },
      { $sort: { _id: 1 } },
    ]);
    // Reservation is the approval in the TCHMB process.
    const rows = groups.map((g) => ({
      month: g._id,
      requests: g.requests,
      requestedMl: g.requestedMl,
      reservedMl: g.reservedMl,
      dispensedMl: g.dispensedMl,
      reservedRate: percent(g.reservedMl, g.requestedMl),
      dispensedRate: percent(g.dispensedMl, g.reservedMl),
    }));
    const t = { requested: sum(rows, 'requestedMl'), reserved: sum(rows, 'reservedMl'), dispensed: sum(rows, 'dispensedMl') };
    return {
      columns: [
        col('month', 'Month'),
        col('requests', 'Requests', 'number'),
        col('requestedMl', 'Requested (mL)', 'number'),
        col('reservedMl', 'Reserved (mL)', 'number'),
        col('dispensedMl', 'Dispensed (mL)', 'number'),
        col('reservedRate', 'Reserved of requested', 'percent'),
        col('dispensedRate', 'Dispensed of reserved', 'percent'),
      ],
      rows,
      summary: [
        { label: 'Requested (mL)', value: t.requested },
        { label: 'Reserved (mL)', value: t.reserved },
        { label: 'Dispensed (mL)', value: t.dispensed },
      ],
    };
  },

  async 'staff-activity'({ range, refs }) {
    const match = { createdAt: between(range), actor: { $ne: null } };
    if (refs.staffId) match.actor = refs.staffId;
    const groups = await AuditLog.aggregate([
      { $match: match },
      { $group: { _id: { actor: '$actor', action: '$action' }, count: { $sum: 1 }, last: { $max: '$createdAt' } } },
      { $sort: { '_id.actor': 1, count: -1 } },
      { $limit: MAX_ROWS },
    ]);
    const users = await User.find({ _id: { $in: [...new Set(groups.map((g) => String(g._id.actor)))] } })
      .select('fullName username role')
      .lean();
    const byId = Object.fromEntries(users.map((u) => [String(u._id), u]));
    const rows = groups.map((g) => {
      const u = byId[String(g._id.actor)] || {};
      return { staff: u.fullName, username: u.username, role: u.role, action: g._id.action, count: g.count, last: g.last };
    });
    return {
      columns: [
        col('staff', 'Name'),
        col('username', 'Username'),
        col('role', 'Role'),
        col('action', 'Action'),
        col('count', 'Times', 'number'),
        col('last', 'Last done', 'datetime'),
      ],
      rows,
      summary: [
        { label: 'Actions recorded', value: sum(rows, 'count') },
        { label: 'People', value: new Set(rows.map((r) => r.username)).size },
      ],
    };
  },

  async delivery({ range, f, refs, user }) {
    const q = { 'dispensing.releaseDate': between(range), 'dispensing.method': { $in: ['Pickup', 'Delivery'] } };
    if (f.facility) q.facility = f.facility;
    if (f.status) q.status = f.status;
    if (refs.staffId) q['dispensing.dispensedBy'] = refs.staffId;
    applyScope(q, user, 'facility', 'facility');
    const docs = await Request.find(q)
      .select('requestNumber recipientName requestType facility status dispensing handover')
      .populate('dispensing.dispensedBy', 'fullName')
      .sort({ 'dispensing.releaseDate': 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((r) => {
      const d = r.dispensing || {};
      const h = r.handover || {};
      return {
        requestNumber: r.requestNumber,
        recipientName: r.recipientName,
        requestType: r.requestType,
        facility: r.facility,
        method: d.method,
        dispensedMl: d.dispensedQuantityMl,
        releaseDate: d.releaseDate,
        dispensedBy: d.dispensedBy && d.dispensedBy.fullName,
        receivedMl: h.quantityReceivedMl,
        handedOverAt: h.handedOverAt,
        receivedBy: h.receivedByName,
        status: r.status,
      };
    });
    return {
      columns: [
        col('requestNumber', 'Request'),
        col('recipientName', 'Recipient'),
        col('requestType', 'Type'),
        col('facility', 'Facility'),
        col('method', 'Method'),
        col('dispensedMl', 'Dispensed (mL)', 'number'),
        col('releaseDate', 'Released', 'datetime'),
        col('dispensedBy', 'Released by'),
        col('receivedMl', 'Received (mL)', 'number'),
        col('handedOverAt', 'Handed over', 'datetime'),
        col('receivedBy', 'Received by'),
        col('status', 'Status'),
      ],
      rows,
      summary: [{ label: 'Releases', value: rows.length }, ...countSummary('Method', countBy(rows, 'method'))],
    };
  },
};

/** Runs a report for the user. Throws 403 for reports outside their permissions. */
async function run(user, key, filters = {}) {
  const def = REPORTS.find((r) => r.key === key);
  if (!def) throw ApiError.notFound('Unknown report');
  if (!canRunReport(user, key)) throw ApiError.forbidden('You do not have access to this report');
  const range = resolveRange(filters);
  if (range.error) throw ApiError.badRequest(range.error);

  // Ignore filters this report does not support, so a stale UI cannot widen or confuse a query.
  const f = {};
  for (const name of def.filters) if (filters[name]) f[name] = filters[name];
  if (f.status && !(STATUS_SETS[key] || []).includes(f.status)) throw ApiError.badRequest(`Unknown status "${f.status}" for this report`);
  const refs = await resolveRefs(f);

  const result = await builders[key]({ range, f, refs, user });
  return {
    key,
    title: `${def.title} Report`,
    range,
    filters: f,
    generatedAt: new Date(),
    truncated: result.rows.length >= MAX_ROWS,
    ...result,
  };
}

module.exports = { run, STATUS_SETS };
