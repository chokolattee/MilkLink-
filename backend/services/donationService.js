// Donations: recording a collection (the actual total collected volume, stored
// as one donation inventory record in an Unpasteurized fridge) and moving
// donations through their stages as the donor screening decision progresses.
//
// Workflow: pickup request with the donor's estimated total (Schedule) -> staff
// review -> donor blood screening -> collection recorded here with the actual
// volume -> Stage A until the donor is Qualified -> Stage B, where staff select
// donations into a batch (batchService). Nothing is batched automatically.
const { Donation, Donor, Schedule, StorageUnit, Counter, File } = require('../models');
const ApiError = require('../utils/ApiError');
const { paginate, searchRegex, sortFrom } = require('../utils/query');
const { withTransaction } = require('../utils/transaction');
const { hasPermission } = require('../utils/permissions');
const { applyScope, assertInScope } = require('../utils/scope');
const { redactDonor, canSeeDonorNames } = require('../utils/donorPrivacy');
const env = require('../config/env');
const audit = require('./auditService');
const notifications = require('./notificationService');
const fileService = require('./fileService');
const { OPEN, loadEligibleDonor } = require('./scheduleService');
const storageUnits = require('./storageUnitService');
const donationStages = require('./donationStageService');
const rules = require('../utils/workflowRules');

const RAW_STAGES = ['RawAwaitingDonorScreening', 'RawForPasteurization'];

async function notifyDonor(donorId, type, title, body, donationId, key) {
  const donor = await Donor.findById(donorId).select('user');
  if (donor && donor.user) {
    await notifications.notify(donor.user, { type, title, body, link: { entityType: 'Donation', entityId: donationId }, dedupeKey: key });
  }
}

/** Why a fridge cannot take collected raw milk, or null when it can. */
function receivingUnitError(unit) {
  if (!unit) return 'Fridge not found';
  if (!unit.active) return `${unit.code} is inactive. Choose an active fridge.`;
  if (unit.storageType !== 'Unpasteurized') return `${unit.code} is a Pasteurized fridge. Collected raw milk goes into an Unpasteurized fridge.`;
  if (unit.capacityMl == null) return `${unit.code} has no maximum capacity set. An admin must set it before milk can be stored.`;
  return null;
}

/**
 * Records a collection: one donation inventory record with the actual total
 * collected volume, placed in the chosen Unpasteurized fridge, in one
 * transaction. A Qualified donor's milk starts in Stage B (awaiting staff
 * selection into a batch); anyone else's stays in Stage A until the screening
 * decision. A repeated Idempotency-Key returns the original donation.
 */
async function create(req, input, idempotencyKey) {
  if (idempotencyKey) {
    const existing = await Donation.findOne({ idempotencyKey });
    if (existing) return { donation: existing, replayed: true };
  }
  if (input.outpost) assertInScope(req.user, 'outpost', input.outpost);
  // Pending (screening in progress) or Qualified donors only; deferred and disqualified donors cannot donate.
  const donor = await loadEligibleDonor(input.donorId);
  const totalMl = rules.toMl(input.totalVolume, input.volumeUnit);
  if (totalMl == null) throw ApiError.badRequest('Enter the total donated volume', [{ field: 'totalVolume', message: 'Required' }]);

  const precheck = await StorageUnit.findById(input.storageUnitId);
  const unitError = receivingUnitError(precheck);
  if (unitError) throw ApiError.badRequest(unitError, [{ field: 'storageUnitId', message: unitError }]);
  assertInScope(req.user, 'facility', precheck.facility);

  const { bloodScreeningOf } = require('./donorService');
  const blood = await bloodScreeningOf(donor._id);
  const stage = rules.collectedDonationStage(donor.eligibilityStatus, blood.recorded);

  try {
    const result = await withTransaction(async (session) => {
      let schedule = null;
      if (input.scheduleId) {
        schedule = await Schedule.findById(input.scheduleId).session(session);
        if (!schedule || String(schedule.donor) !== String(donor._id)) throw ApiError.badRequest('Schedule does not belong to this donor');
        if (!OPEN.includes(schedule.status)) throw ApiError.conflict(`Schedule is already ${schedule.status}`);
        if (schedule.outpost) assertInScope(req.user, 'outpost', schedule.outpost);
      }

      // Claiming the fridge first makes concurrent collections into it conflict,
      // so the capacity check below always sees the other one's milk.
      const unit = await StorageUnit.findOneAndUpdate({ _id: input.storageUnitId }, { $set: { lastReceivedAt: new Date() } }, { returnDocument: 'after', session });
      const err = receivingUnitError(unit);
      if (err) throw ApiError.badRequest(err);
      const occupied = (await storageUnits.occupiedByCode([unit.code], session))[unit.code] || 0;
      if (totalMl > unit.capacityMl - occupied) {
        throw ApiError.conflict(`${unit.code} has ${Math.max(unit.capacityMl - occupied, 0)} mL free; this donation needs ${totalMl} mL. Choose another fridge.`);
      }

      const donationCode = await Counter.next('DO', session);
      const now = new Date();
      const milkStage = stage === 'ScheduledForPasteurization' ? 'RawForPasteurization' : 'RawAwaitingDonorScreening';
      const rawDays = env.policies.rawShelfLifeDays;
      const [created] = await Donation.create(
        [
          {
            donationCode,
            donor: donor._id,
            schedule: schedule ? schedule._id : null,
            collectionDate: input.collectionDate,
            collectionTime: input.collectionTime,
            // A scheduled collection keeps its schedule's outpost (or none, e.g. a hospital
            // pickup); the client cannot substitute another. Unscheduled ones use the form value.
            collectionOutpost: (schedule ? schedule.outpost : input.outpost) || undefined,
            // Donor's estimate (from the request) kept apart from the actual volume.
            estimatedVolume: schedule && schedule.estimatedVolume != null ? schedule.estimatedVolume : null,
            estimatedVolumeUnit: schedule && schedule.estimatedVolume != null ? schedule.estimatedVolumeUnit : null,
            estimatedVolumeMl: schedule && schedule.estimatedVolumeMl ? schedule.estimatedVolumeMl : null,
            totalVolume: input.totalVolume,
            volumeUnit: input.volumeUnit,
            totalVolumeMl: totalMl,
            // The schedule's chosen child, else the only registered child, else not specified.
            childId: (schedule && schedule.child) || (donor.children.length === 1 ? donor.children[0]._id : null),
            donationStage: stage,
            milkStage,
            inventoryState: 'InStock',
            facility: unit.facility,
            storageUnit: unit.code,
            storageDate: now,
            rawExpirationDate: rawDays ? new Date(new Date(input.collectionDate).getTime() + rawDays * 86400000) : null,
            assignedPersonnel: [req.user._id],
            movements: [
              { activity: 'Stored', at: now, by: req.user._id, toStage: milkStage, quantityMl: totalMl, location: `${unit.facility} / ${unit.code}`, remarks: 'Collection recorded' },
            ],
            collectionDetails: {
              pickupPersonnel: req.user._id,
              location: input.location,
              bloodSampleStatus: input.bloodSampleStatus,
              notes: input.notes,
              recordedBy: req.user._id,
              recordedAt: now,
            },
            stageHistory: [{ to: stage, by: req.user._id, at: now, note: 'Collection recorded' }],
            idempotencyKey: idempotencyKey || null,
          },
        ],
        { session }
      );

      if (schedule) {
        schedule.status = 'Collected';
        schedule.donation = created._id;
        schedule.collectionConfirmation = { confirmedBy: req.user._id, confirmedAt: now };
        await schedule.save({ session });
      }

      await audit.log({
        req,
        action: 'donation.recorded',
        entityType: 'Donation',
        entityId: created._id,
        details: { donationCode, totalVolume: created.totalVolume, volumeUnit: created.volumeUnit, totalVolumeMl: totalMl, estimatedVolumeMl: created.estimatedVolumeMl, storageUnit: unit.code, donationStage: stage, milkStage },
        session,
      });
      return { donation: created };
    });

    await notifyDonor(donor._id, 'donation.recorded', 'Donation recorded', `Thank you! Donation ${result.donation.donationCode} was recorded.`, result.donation._id, `donation:${result.donation._id}:recorded`);
    return { donation: result.donation.toJSON(), replayed: false };
  } catch (err) {
    if (err && err.code === 11000 && err.keyPattern && err.keyPattern.idempotencyKey) {
      return { donation: await Donation.findOne({ idempotencyKey }), replayed: true };
    }
    throw err;
  }
}

/**
 * Corrects the actual collected volume of a donation before processing starts
 * (raw milk, in stock, not in a batch). Requires a reason; audited. After that
 * the volume is locked (models/Donation.js lockVolume).
 */
async function correctVolume(req, id, { totalVolume, volumeUnit, reason }) {
  const totalMl = rules.toMl(totalVolume, volumeUnit);
  if (totalMl == null) throw ApiError.badRequest('Enter the actual collected volume', [{ field: 'totalVolume', message: 'Required' }]);
  return withTransaction(async (session) => {
    const d = await Donation.findById(id).session(session);
    if (!d) throw ApiError.notFound('Donation not found');
    assertInScope(req.user, 'facility', d.facility);
    if (d.batch || d.inventoryState !== 'InStock' || !RAW_STAGES.includes(d.milkStage)) {
      throw ApiError.conflict('The collected volume cannot be changed once the donation is in a batch or processing has started');
    }
    if (d.storageUnit && totalMl > d.totalVolumeMl) {
      const unit = await StorageUnit.findOneAndUpdate({ code: d.storageUnit }, { $set: { lastReceivedAt: new Date() } }, { returnDocument: 'after', session });
      if (unit && unit.capacityMl != null) {
        const occupied = (await storageUnits.occupiedByCode([unit.code], session))[unit.code] || 0;
        if (totalMl - d.totalVolumeMl > unit.capacityMl - occupied) throw ApiError.conflict(`${unit.code} does not have room for the corrected volume`);
      }
    }
    const before = { totalVolume: d.totalVolume, volumeUnit: d.volumeUnit, totalVolumeMl: d.totalVolumeMl };
    d.totalVolume = totalVolume;
    d.volumeUnit = volumeUnit;
    d.totalVolumeMl = totalMl;
    d.movements.push({ activity: 'VolumeCorrected', by: req.user._id, fromStage: d.milkStage, toStage: d.milkStage, quantityMl: totalMl, remarks: `${before.totalVolumeMl} mL -> ${totalMl} mL: ${reason}` });
    await d.save({ session });
    await audit.log({ req, action: 'donation.volume_corrected', entityType: 'Donation', entityId: d._id, details: { donationCode: d.donationCode, fromMl: before.totalVolumeMl, toMl: totalMl }, session });
    return d;
  });
}

/**
 * Applies a donor's current screening status to their donations still waiting
 * on it (AWAITING_DONOR_STAGES). Qualified moves the milk from Stage A to
 * Stage B, where staff may select it into a batch; otherwise the donation shows
 * the donor's stage and the milk stays in Stage A (never eligible for
 * pasteurization or dispensing). Called after every screening decision.
 */
async function syncDonorDonations(req, donorId) {
  if (!donorId || !req || !req.user) return;
  const donor = await Donor.findById(donorId).select('eligibilityStatus');
  if (!donor) return;
  const { bloodScreeningOf } = require('./donorService');
  const blood = await bloodScreeningOf(donorId);
  const to = rules.collectedDonationStage(donor.eligibilityStatus, blood.recorded);
  const waiting = await Donation.find({ donor: donorId, donationStage: { $in: rules.AWAITING_DONOR_STAGES } }).select('_id donationCode');
  if (!waiting.length) return;
  await withTransaction(async (session) => {
    const moved = await donationStages.setStage(waiting.map((d) => d._id), to, req.user._id, `Donor screening: ${donor.eligibilityStatus}`, session, rules.AWAITING_DONOR_STAGES);
    if (to !== 'ScheduledForPasteurization' || !moved.length) return;
    const released = await donationStages.setMilkStage(moved.map((d) => d._id), 'RawForPasteurization', req.user._id, 'Donor screening confirmed: Qualified', session);
    for (const d of released) {
      await audit.log({ req, action: 'donation.stage_changed', entityType: 'Donation', entityId: d._id, details: { donationCode: d.donationCode, from: 'RawAwaitingDonorScreening', to: 'RawForPasteurization' }, session });
    }
  });
}

async function list(req, query, pagination) {
  const filter = {};
  if (query.donor) filter.donor = query.donor;
  if (query.donationStage) filter.donationStage = query.donationStage;
  if (query.milkStage) filter.milkStage = query.milkStage;
  if (query.outpost) filter.collectionOutpost = query.outpost;
  if (query.from || query.to) {
    filter.collectionDate = {};
    if (query.from) filter.collectionDate.$gte = query.from;
    if (query.to) filter.collectionDate.$lte = query.to;
  }
  const rx = searchRegex(query.q);
  if (rx) filter.donationCode = rx;
  if (hasPermission(req.user, 'collection.manage') && !hasPermission(req.user, 'storage.manage', 'laboratory.manage', 'donors.manage')) {
    applyScope(filter, req.user, 'outpost', 'collectionOutpost');
  }
  const page = await paginate(Donation, filter, pagination, {
    sort: sortFrom(
      query.sort,
      { donationCode: 'donationCode', collectionDate: 'collectionDate', totalVolumeMl: 'totalVolumeMl', donationStage: 'donationStage', milkStage: 'milkStage', outpost: 'collectionOutpost' },
      { collectionDate: -1 }
    ),
    select: '-stageHistory -movements',
    populate: [
      { path: 'donor', select: 'donorCode firstName middleName lastName donorType' },
      // Batch number only, so list screens can offer the batch QR label.
      { path: 'batch', select: 'batchNumber status stage' },
    ],
  });
  return { ...page, items: page.items.map((i) => redactDonor(req.user, typeof i.toJSON === 'function' ? i.toJSON() : i)) };
}

/**
 * One donation with its full traceability: donor reference, stages, storage,
 * batch, and every movement. Donor contact details and children are included
 * only for accounts that may view donor records.
 */
async function get(req, id) {
  const d = await Donation.findById(id)
    .populate('donor', 'donorCode firstName middleName lastName contactNumber children eligibilityStatus donorType')
    .populate('collectionDetails.recordedBy collectionDetails.pickupPersonnel stageHistory.by movements.by assignedPersonnel', 'fullName')
    .populate('collectionDetails.signedWaiver', 'originalFilename mimeType')
    .populate('batch', 'batchNumber status stage approvalStatus labStatus createdAt donationCount totalVolumeMl expiration');
  if (!d) throw ApiError.notFound('Donation not found');
  const json = d.toJSON();
  const donor = json.donor;
  redactDonor(req.user, json);
  if (donor && canSeeDonorNames(req.user)) {
    Object.assign(json.donor, { contactNumber: donor.contactNumber, children: donor.children, eligibilityStatus: donor.eligibilityStatus, donorType: donor.donorType });
  }
  return json;
}

/** Donor view: quantities and stages only, never editable and without staff notes or names. */
async function mine(user) {
  if (!user.donor) return [];
  return Donation.find({ donor: user.donor })
    .sort({ collectionDate: -1 })
    .limit(100)
    .select('donationCode schedule collectionDate collectionTime collectionOutpost collectionDetails.location collectionDetails.pickupPersonnel collectionDetails.recordedAt estimatedVolume estimatedVolumeUnit estimatedVolumeMl totalVolumeMl totalVolume volumeUnit donationStage milkStage createdAt updatedAt stageHistory.from stageHistory.to stageHistory.at')
    // Staff-verified record plus the donor's own estimate from the linked request, so both can be compared.
    .populate('collectionDetails.pickupPersonnel', 'fullName')
    .populate('schedule', 'scheduleCode status collectionMethod outpost pickupAt estimatedVolume estimatedVolumeUnit estimatedVolumeMl');
}

async function attachWaiver(req, id, file) {
  if (!file) throw ApiError.badRequest('Attach the signed waiver in the "file" field');
  const donation = await Donation.findById(id);
  if (!donation) throw ApiError.notFound('Donation not found');
  if (donation.collectionDetails.signedWaiver) throw ApiError.conflict('A signed waiver is already attached');
  const doc = await fileService.createFile(file, 'donation-waiver', {
    uploadedBy: req.user._id,
    related: { model: 'Donation', id: donation._id },
    protectedRecord: true,
  });
  donation.collectionDetails.signedWaiver = doc._id;
  await donation.save();
  await audit.log({ req, action: 'donation.waiver_attached', entityType: 'Donation', entityId: donation._id });
  return File.findById(doc._id);
}

module.exports = { create, correctVolume, list, get, mine, syncDonorDonations, attachWaiver };
