// Phase 10: operational reports. Every report is read-only, limited to the
// caller's permissions and assigned outposts/facilities, and capped at MAX_ROWS.
const { statuses } = require('../config/contracts');
const { Donor, DonorApplication, Recipient, RecipientApplication, Donation, Inventory, MilkBatch, Request, User, AuditLog } = require('../models');
const ApiError = require('../utils/ApiError');
const { applyScope } = require('../utils/scope');
const { REPORTS, MAX_ROWS, canRunReport, resolveRange, percent } = require('../utils/reportRules');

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
  'donation-collection': statuses.collectionStatuses,
  inventory: statuses.inventoryStatuses,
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
    const docs = await Donor.find(q).sort({ eligibilityStatus: 1, lastName: 1 }).limit(MAX_ROWS).lean();
    const rows = docs.map((d) => ({
      donorCode: d.donorCode,
      name: fullName(d),
      donorType: d.donorType,
      eligibilityStatus: d.eligibilityStatus,
      verificationStatus: d.verificationStatus,
      applicationDate: d.applicationDate,
      updatedAt: d.updatedAt,
    }));
    return {
      columns: [
        col('donorCode', 'Donor code'),
        col('name', 'Name'),
        col('donorType', 'Donor type'),
        col('eligibilityStatus', 'Eligibility'),
        col('verificationStatus', 'Verification'),
        col('applicationDate', 'Registered', 'date'),
        col('updatedAt', 'Last updated', 'date'),
      ],
      rows,
      summary: [{ label: 'Donors', value: rows.length }, ...countSummary('Eligibility', countBy(rows, 'eligibilityStatus'))],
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
      .select('referenceNumber recipient submittedAt status reviewedAt')
      .populate('recipient', 'recipientCode child.name')
      .sort({ submittedAt: 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((a) => ({
      referenceNumber: a.referenceNumber,
      recipientCode: a.recipient && a.recipient.recipientCode,
      childName: a.recipient && a.recipient.child && a.recipient.child.name,
      submittedAt: a.submittedAt,
      status: a.status,
      reviewedAt: a.reviewedAt,
    }));
    return {
      columns: [
        col('referenceNumber', 'Reference'),
        col('recipientCode', 'Recipient code'),
        col('childName', 'Child'),
        col('submittedAt', 'Submitted', 'datetime'),
        col('status', 'Status'),
        col('reviewedAt', 'Reviewed', 'datetime'),
      ],
      rows,
      summary: [{ label: 'Applications', value: rows.length }, ...countSummary('Status', countBy(rows, 'status'))],
    };
  },

  async 'donation-collection'({ range, f, refs, user }) {
    const q = { collectionDate: between(range) };
    if (f.outpost) q.collectionOutpost = f.outpost;
    if (f.status) q.collectionStatus = f.status;
    if (refs.donorId) q.donor = refs.donorId;
    if (refs.staffId) q['collectionDetails.recordedBy'] = refs.staffId;
    applyScope(q, user, 'outpost', 'collectionOutpost');
    const docs = await Donation.find(q)
      .select('-bags -statusHistory')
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
      bagCount: d.bagCount,
      totalVolumeMl: d.totalVolumeMl,
      collectionStatus: d.collectionStatus,
      screeningStatus: d.screeningStatus,
      recordedBy: d.collectionDetails && d.collectionDetails.recordedBy && d.collectionDetails.recordedBy.fullName,
    }));
    return {
      columns: [
        col('donationCode', 'Donation'),
        col('donorCode', 'Donor code'),
        col('donorName', 'Donor'),
        col('collectionDate', 'Collected', 'date'),
        col('outpost', 'Outpost'),
        col('bagCount', 'Bags', 'number'),
        col('totalVolumeMl', 'Volume (mL)', 'number'),
        col('collectionStatus', 'Collection'),
        col('screeningStatus', 'Screening'),
        col('recordedBy', 'Recorded by'),
      ],
      rows,
      summary: [
        { label: 'Donations', value: rows.length },
        { label: 'Bags', value: sum(rows, 'bagCount') },
        { label: 'Total volume (mL)', value: sum(rows, 'totalVolumeMl') },
      ],
    };
  },

  async outpost({ range, f, user }) {
    const match = { collectionDate: between(range), collectionStatus: { $ne: 'Cancelled' } };
    if (f.outpost) match.collectionOutpost = f.outpost;
    applyScope(match, user, 'outpost', 'collectionOutpost');
    const groups = await Donation.aggregate([
      { $match: match },
      {
        $group: {
          _id: { $ifNull: ['$collectionOutpost', 'Unspecified'] },
          donations: { $sum: 1 },
          bags: { $sum: '$bagCount' },
          volumeMl: { $sum: '$totalVolumeMl' },
          donors: { $addToSet: '$donor' },
        },
      },
      { $project: { outpost: '$_id', donations: 1, bags: 1, volumeMl: 1, donors: { $size: '$donors' } } },
      { $sort: { volumeMl: -1 } },
    ]);
    const rows = groups.map(({ _id, ...g }) => g);
    return {
      columns: [
        col('outpost', 'Outpost'),
        col('donations', 'Donations', 'number'),
        col('donors', 'Donors', 'number'),
        col('bags', 'Bags', 'number'),
        col('volumeMl', 'Volume (mL)', 'number'),
      ],
      rows,
      summary: [
        { label: 'Outposts', value: rows.length },
        { label: 'Donations', value: sum(rows, 'donations') },
        { label: 'Total volume (mL)', value: sum(rows, 'volumeMl') },
      ],
    };
  },

  async inventory({ range, f, refs, user }) {
    const q = { storageDate: between(range) };
    if (f.facility) q.facility = f.facility;
    if (f.status) q.status = f.status;
    if (refs.batchId) q.batch = refs.batchId;
    applyScope(q, user, 'facility', 'facility');
    const docs = await Inventory.find(q)
      .select('-movements -pendingTransfer')
      .populate('batch', 'batchNumber')
      .sort({ storageDate: 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((i) => ({
      inventoryCode: i.inventoryCode,
      unitType: i.unitType,
      bagCode: i.bagCode,
      batchNumber: i.batch && i.batch.batchNumber,
      bottleNumber: i.bottleNumber,
      facility: i.facility,
      storageUnit: i.storageUnit,
      status: i.status,
      currentVolumeMl: i.currentVolumeMl,
      allocatedVolumeMl: i.allocatedVolumeMl,
      storageDate: i.storageDate,
      expirationDate: i.expirationDate,
    }));
    const byStatus = {};
    for (const r of rows) byStatus[r.status] = (byStatus[r.status] || 0) + (r.currentVolumeMl || 0);
    return {
      columns: [
        col('inventoryCode', 'Inventory code'),
        col('unitType', 'Unit'),
        col('bagCode', 'Bag code'),
        col('batchNumber', 'Batch'),
        col('bottleNumber', 'Bottle', 'number'),
        col('facility', 'Facility'),
        col('storageUnit', 'Storage unit'),
        col('status', 'Status'),
        col('currentVolumeMl', 'Current (mL)', 'number'),
        col('allocatedVolumeMl', 'Allocated (mL)', 'number'),
        col('storageDate', 'Stored', 'date'),
        col('expirationDate', 'Expires', 'date'),
      ],
      rows,
      summary: [
        { label: 'Records', value: rows.length },
        { label: 'Current volume (mL)', value: sum(rows, 'currentVolumeMl') },
        ...Object.entries(byStatus).map(([k, v]) => ({ label: `${k} (mL)`, value: v })),
      ],
    };
  },

  async laboratory({ range, f, refs }) {
    const q = { createdAt: between(range) };
    if (refs.batchId) q._id = refs.batchId;
    if (f.status) q.labStatus = f.status;
    const docs = await MilkBatch.find(q).select('-bottles -statusHistory').sort({ createdAt: 1 }).limit(MAX_ROWS).lean();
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
    const docs = await MilkBatch.find(q).select('-bottles.bags -statusHistory').sort({ createdAt: 1 }).limit(MAX_ROWS).lean();
    const step = (b, k) => (b.processing && b.processing[k]) || {};
    const rows = docs.map((b) => ({
      batchNumber: b.batchNumber,
      bottleCount: b.bottleCount,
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
        col('bottleCount', 'Bottles', 'number'),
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
        { label: 'Bottles', value: sum(rows, 'bottleCount') },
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
      .select('-bottles -statusHistory')
      .populate('processing.finalApproval.approvedBy', 'fullName')
      .sort({ createdAt: 1 })
      .limit(MAX_ROWS)
      .lean();
    const rows = docs.map((b) => {
      const fa = (b.processing && b.processing.finalApproval) || {};
      return {
        batchNumber: b.batchNumber,
        createdAt: b.createdAt,
        donations: (b.donations || []).length,
        bottleCount: b.bottleCount,
        totalVolumeMl: b.totalVolumeMl,
        status: b.status,
        approvalStatus: b.approvalStatus,
        approvedBy: fa.approvedBy && fa.approvedBy.fullName,
        approvedAt: fa.approvedAt,
      };
    });
    return {
      columns: [
        col('batchNumber', 'Batch'),
        col('createdAt', 'Created', 'date'),
        col('donations', 'Donations', 'number'),
        col('bottleCount', 'Bottles', 'number'),
        col('totalVolumeMl', 'Volume (mL)', 'number'),
        col('status', 'Status'),
        col('approvalStatus', 'Approval'),
        col('approvedBy', 'Decided by'),
        col('approvedAt', 'Decided', 'date'),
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
      .select('requestNumber recipientName childName requestType facility ward requestedQuantityMl approvedQuantityMl dispensing.dispensedQuantityMl status requestDate')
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
      approvedMl: r.approvedQuantityMl,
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
        col('approvedMl', 'Approved (mL)', 'number'),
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
          completed: { $sum: { $cond: [{ $eq: ['$status', 'Completed'] }, 1, 0] } },
          requestedMl: { $sum: '$requestedQuantityMl' },
          approvedMl: { $sum: { $ifNull: ['$approvedQuantityMl', 0] } },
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
      approvedMl: g.approvedMl,
      dispensedMl: g.dispensedMl,
      fulfilment: percent(g.dispensedMl, g.approvedMl),
    }));
    return {
      columns: [
        col('requestType', 'Type'),
        col('requests', 'Requests', 'number'),
        col('completed', 'Completed', 'number'),
        col('requestedMl', 'Requested (mL)', 'number'),
        col('approvedMl', 'Approved (mL)', 'number'),
        col('dispensedMl', 'Dispensed (mL)', 'number'),
        col('fulfilment', 'Dispensed of approved', 'percent'),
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
          approvedMl: { $sum: { $ifNull: ['$approvedQuantityMl', 0] } },
          dispensedMl: { $sum: { $ifNull: ['$dispensing.dispensedQuantityMl', 0] } },
        },
      },
      { $sort: { _id: 1 } },
    ]);
    const rows = groups.map((g) => ({
      month: g._id,
      requests: g.requests,
      requestedMl: g.requestedMl,
      approvedMl: g.approvedMl,
      dispensedMl: g.dispensedMl,
      approvedRate: percent(g.approvedMl, g.requestedMl),
      dispensedRate: percent(g.dispensedMl, g.approvedMl),
    }));
    const t = { requested: sum(rows, 'requestedMl'), approved: sum(rows, 'approvedMl'), dispensed: sum(rows, 'dispensedMl') };
    return {
      columns: [
        col('month', 'Month'),
        col('requests', 'Requests', 'number'),
        col('requestedMl', 'Requested (mL)', 'number'),
        col('approvedMl', 'Approved (mL)', 'number'),
        col('dispensedMl', 'Dispensed (mL)', 'number'),
        col('approvedRate', 'Approved of requested', 'percent'),
        col('dispensedRate', 'Dispensed of approved', 'percent'),
      ],
      rows,
      summary: [
        { label: 'Requested (mL)', value: t.requested },
        { label: 'Approved (mL)', value: t.approved },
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
    if (refs.staffId) q.$or = [{ 'dispensing.dispensedBy': refs.staffId }, { 'dispensing.deliveryDetails.courier': refs.staffId }];
    applyScope(q, user, 'facility', 'facility');
    const docs = await Request.find(q)
      .select('requestNumber recipientName requestType facility status dispensing')
      .populate('dispensing.deliveryDetails.courier', 'fullName')
      .populate('dispensing.dispensedBy', 'fullName')
      .sort({ 'dispensing.releaseDate': 1 })
      .limit(MAX_ROWS)
      .lean();
    // The delivery address is left out on purpose: reports are shared more widely than request records.
    const rows = docs.map((r) => {
      const d = r.dispensing || {};
      const dd = d.deliveryDetails || {};
      return {
        requestNumber: r.requestNumber,
        recipientName: r.recipientName,
        requestType: r.requestType,
        facility: r.facility,
        method: d.method,
        dispensedMl: d.dispensedQuantityMl,
        releaseDate: d.releaseDate,
        dispensedBy: d.dispensedBy && d.dispensedBy.fullName,
        courier: dd.courier && dd.courier.fullName,
        deliveredAt: dd.deliveredAt,
        receivedBy: dd.acknowledgedBy || d.receivingPerson,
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
        col('courier', 'Courier'),
        col('deliveredAt', 'Delivered', 'datetime'),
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
