// Pure donor, donation and milk-stage rules (no DB imports) so they can be unit-tested.
// Clinical criteria are not defined here: MilkLink only applies the configured
// policy values (config/env.js policies) and the decisions staff record.
const { statuses } = require('../config/contracts');

const DAY_MS = 24 * 60 * 60 * 1000;
const REMARKS_REQUIRED = new Set(statuses.eligibilityRemarksRequired);
const DEFERRED = new Set(['TemporarilyDeferred', 'PermanentlyDeferred']);

/** Adds whole calendar months; the 31st plus one month ends on the last day of the next month. */
function addMonths(date, months) {
  const d = new Date(date);
  const day = d.getDate();
  const out = new Date(d.getFullYear(), d.getMonth() + months, 1, d.getHours(), d.getMinutes(), d.getSeconds(), d.getMilliseconds());
  const last = new Date(out.getFullYear(), out.getMonth() + 1, 0).getDate();
  out.setDate(Math.min(day, last));
  return out;
}

/**
 * Postpartum rule: a mother may be screened only until her youngest child
 * (latest recorded date of birth / delivery) reaches `months`. Never guesses:
 * without a recorded date the result is `unknown`, not eligible or ineligible.
 */
function postpartumEligibility(children, months, now = new Date()) {
  const dates = (children || [])
    .map((c) => (c && c.dateOfBirth ? new Date(c.dateOfBirth) : null))
    .filter((d) => d && !Number.isNaN(d.getTime()));
  if (!dates.length) {
    return { status: 'Unknown', eligible: false, unknown: true, months, deliveryDate: null, eligibleUntil: null, reason: 'No child date of birth or delivery date is recorded.' };
  }
  const deliveryDate = new Date(Math.max(...dates.map((d) => d.getTime())));
  const eligibleUntil = addMonths(deliveryDate, months);
  const eligible = now.getTime() < eligibleUntil.getTime();
  const period = months % 12 === 0 ? `${months / 12} year${months === 12 ? '' : 's'}` : `${months} months`;
  return {
    status: eligible ? 'WithinPeriod' : 'PastPeriod',
    eligible,
    unknown: false,
    months,
    deliveryDate,
    eligibleUntil,
    reason: eligible
      ? null
      : `The youngest child is already ${period} old or older (born ${deliveryDate.toISOString().slice(0, 10)}). Donor screening is allowed only within ${period} after giving birth.`,
  };
}

/** Returns an error message, or null when the screening decision is complete. */
function eligibilityDecisionError(status, notes) {
  if (!statuses.eligibilityStatuses.includes(status)) return `Unknown screening status ${status}`;
  if (REMARKS_REQUIRED.has(status) && !(notes && String(notes).trim())) return 'Enter the remarks or reason for this decision';
  return null;
}

/** Donors whose screening is Pending or Qualified may request pickups; deferred or disqualified donors may not. */
function canRequestPickup(eligibilityStatus) {
  return eligibilityStatus === 'Pending' || eligibilityStatus === 'Qualified';
}

function donorStage(eligibilityStatus, hasBloodScreening) {
  if (eligibilityStatus === 'Qualified') return 'DonorQualified';
  if (DEFERRED.has(eligibilityStatus)) return 'DonorDeferred';
  if (eligibilityStatus === 'Disqualified') return 'DonorDisqualified';
  return hasBloodScreening ? 'DonorScreening' : 'PendingDonorBloodScreening';
}

// Donation stages a collected donation holds while its donor is not Qualified.
// Its raw milk stays in stage A (RawAwaitingDonorScreening) meanwhile.
const AWAITING_DONOR_STAGES = ['PendingDonorBloodScreening', 'DonorScreening', 'DonorDeferred', 'DonorDisqualified'];

/**
 * donationStage of a newly collected donation: a Qualified donor's milk goes
 * straight on to pasteurization; anyone else's waits on the donor screening.
 */
function collectedDonationStage(eligibilityStatus, hasBloodScreening) {
  const donor = donorStage(eligibilityStatus, hasBloodScreening);
  return donor === 'DonorQualified' ? 'ScheduledForPasteurization' : donor;
}

/** Donor-facing stage of a pickup request that has no donation recorded yet. */
function pickupRequestStage(schedule, eligibilityStatus, hasBloodScreening) {
  if (['Rejected', 'Cancelled', 'Missed'].includes(schedule.status)) return 'Rejected';
  if (schedule.status === 'Requested') return 'PendingPickupRequest';
  const donor = donorStage(eligibilityStatus, hasBloodScreening);
  return donor === 'DonorQualified' ? 'PendingMilkCollection' : donor;
}

/**
 * Stage A-D a batch's milk (and every donation in it) is in for each batch
 * status (statuses.json batchStatuses). The culture wait (stage C) starts once
 * pasteurization is completed. Rejected milk leaves the stages.
 */
const BATCH_STAGE = {
  Draft: 'RawForPasteurization',
  PrePasteurizationTesting: 'RawForPasteurization',
  Pasteurization: 'RawForPasteurization',
  PostPasteurizationTesting: 'PasteurizedAwaitingCulture',
  Cooling: 'PasteurizedAwaitingCulture',
  PendingApproval: 'PasteurizedAwaitingCulture',
  Approved: 'PasteurizedForDispensing',
  Rejected: null,
};

/** donationStage that follows a batch status change for the batch's donations. */
const BATCH_DONATION_STAGE = {
  Draft: 'ScheduledForPasteurization',
  PrePasteurizationTesting: 'ScheduledForPasteurization',
  Pasteurization: 'ScheduledForPasteurization',
  PostPasteurizationTesting: 'ProcessingMilkScreening',
  Cooling: 'ProcessingMilkScreening',
  PendingApproval: 'ProcessingMilkScreening',
  Approved: 'Completed',
  Rejected: 'Rejected',
};

/**
 * The only stage moves a donation inventory record may make. Anything else is
 * rejected, so milk can never skip screening, pasteurization, culture results
 * or approval.
 */
const STAGE_MOVES = {
  RawAwaitingDonorScreening: ['RawForPasteurization'],
  RawForPasteurization: ['PasteurizedAwaitingCulture'],
  PasteurizedAwaitingCulture: ['PasteurizedForDispensing'],
  PasteurizedForDispensing: [],
};

function stageMoveError(from, to) {
  return (STAGE_MOVES[from] || []).includes(to) ? null : `Milk cannot move from ${from} to ${to}`;
}

/**
 * Why `quantityMl` of a batch cannot be reserved, or null when it can. Only an
 * Approved batch in stage D, unexpired, with that much unreserved volume left.
 */
function dispenseProblem(batch, quantityMl, now = new Date()) {
  if (!batch) return 'not found';
  if (batch.status !== 'Approved' || batch.stage !== 'PasteurizedForDispensing') return 'not approved for dispensing (stage D)';
  const exp = batch.expiration && batch.expiration.expirationDate;
  if (exp && new Date(exp) <= now) return 'expired';
  if (!(quantityMl > 0)) return 'enter a volume greater than 0';
  if (!(batch.availableVolumeMl > 0)) return 'no volume left';
  if (quantityMl > batch.availableVolumeMl) return `only ${batch.availableVolumeMl} mL left`;
  return null;
}

/** Initials-only form of a name for screens that may not show the full name ("Maria C. Santos" -> "M. C. S."). */
function maskName(...parts) {
  const initials = parts
    .join(' ')
    .split(/\s+/)
    .filter(Boolean)
    .map((w) => `${w[0].toUpperCase()}.`);
  return initials.join(' ') || null;
}

/** Expiration date from the approved shelf life, counted from the pasteurization date. */
function expirationFromShelfLife(basisDate, months) {
  if (!basisDate || !(months > 0)) return null;
  return addMonths(basisDate, months);
}

/** Shelf-life state of a unit: Expired, NearExpiration, Ok, or NoDate. */
function shelfLife(expirationDate, nearDays, now = new Date()) {
  if (!expirationDate) return { state: 'NoDate', daysRemaining: null };
  const ms = new Date(expirationDate).getTime() - now.getTime();
  const daysRemaining = Math.ceil(ms / DAY_MS);
  if (ms <= 0) return { state: 'Expired', daysRemaining: 0 };
  return { state: daysRemaining <= nearDays ? 'NearExpiration' : 'Ok', daysRemaining };
}

/** Converts an entered volume to mL. */
function toMl(volume, unit) {
  const n = Number(volume);
  if (!(n > 0)) return null;
  return Math.round((unit === 'L' ? n * 1000 : n) * 100) / 100;
}

module.exports = {
  addMonths,
  postpartumEligibility,
  eligibilityDecisionError,
  canRequestPickup,
  donorStage,
  AWAITING_DONOR_STAGES,
  collectedDonationStage,
  pickupRequestStage,
  BATCH_STAGE,
  BATCH_DONATION_STAGE,
  STAGE_MOVES,
  stageMoveError,
  dispenseProblem,
  maskName,
  expirationFromShelfLife,
  shelfLife,
  toMl,
};
