// Pure rules for milk requests (no DB imports) so they can be unit-tested.
//
// TCHMB flow: Pending -> Reserved -> Done, or Canceled from Pending/Reserved.
// Reserving whole released bottles is the approval; there is no separate
// Approved status. Dispensing is recorded on a Reserved request; the request
// becomes Done only when the hand-over signature is stored.

const CLOSED = ['Done', 'Canceled'];

// action -> allowed current statuses
const ACTION_FROM = {
  reserve: ['Pending'],
  dispense: ['Reserved'],
  handover: ['Reserved'],
  cancel: ['Pending', 'Reserved'],
};

function actionError(action, status) {
  const from = ACTION_FROM[action];
  if (!from) return `Unknown action ${action}`;
  return from.includes(status) ? null : `Cannot ${action} a request that is ${status}`;
}

/** Total requested volume = daily requested volume x number of days. */
function totalVolume(dailyVolumeMl, durationDays) {
  const daily = Number(dailyVolumeMl);
  const days = Number(durationDays);
  if (!(daily > 0) || !(days > 0)) return null;
  return Math.round(daily * days);
}

/**
 * Milk requirement entered at application approval, in mL:
 *   PerDay      daily = volume
 *   PerFeeding  daily = volume x feedings per day
 *   Other       daily = the equivalent daily volume the assessor enters
 * total = daily x number of days. Null daily/total when they cannot be worked out.
 */
function assessmentTotals(a) {
  if (!a) return { volumeMl: null, dailyVolumeMl: null, totalMl: null };
  const volumeMl = a.volume > 0 ? (a.volumeUnit === 'L' ? a.volume * 1000 : a.volume) : null;
  let daily = null;
  if (a.frequency === 'PerDay') daily = volumeMl;
  else if (a.frequency === 'PerFeeding') daily = volumeMl && a.feedingsPerDay > 0 ? volumeMl * a.feedingsPerDay : null;
  else if (a.frequency === 'Other') daily = a.dailyVolumeMl > 0 ? a.dailyVolumeMl : null;
  daily = daily == null ? null : Math.round(daily);
  return { volumeMl, dailyVolumeMl: daily, totalMl: totalVolume(daily, a.durationDays) };
}

/** Whether an assessment covers the given date. */
function assessmentCurrent(assessment, now = new Date()) {
  if (!assessment || assessment.assessedQuantityMl == null) return false;
  if (assessment.periodStart && new Date(assessment.periodStart) > now) return false;
  if (assessment.periodEnd && new Date(assessment.periodEnd) < now) return false;
  return true;
}

/**
 * Review notes for the admin. Nothing here decides for the admin: the
 * reservation itself only checks stock, never clinical criteria.
 */
function reviewNotes({ request, assessment, availableMl, hasPrescription, hasClinicalAbstract, now = new Date() }) {
  const notes = [];
  if (!assessmentCurrent(assessment, now)) notes.push('The recipient has no current milk assessment');
  else if (request.requestedQuantityMl > assessment.assessedQuantityMl) {
    notes.push(`Requested ${request.requestedQuantityMl} mL is more than the assessed ${assessment.assessedQuantityMl} mL`);
  }
  if (!hasPrescription) notes.push('No prescription is attached');
  if (!hasClinicalAbstract) notes.push('No clinical abstract is attached');
  if (availableMl < request.requestedQuantityMl) notes.push(`Short by ${request.requestedQuantityMl - availableMl} mL: only ${availableMl} mL of released milk is available`);
  return notes;
}

/**
 * Checks bottles picked for a reservation.
 * bottles: [{ code, volumeMl, ok, reason }]. Returns { errors, selectedMl, shortMl }.
 */
function reservationCheck(bottles, requestedMl) {
  const errors = [];
  if (!bottles.length) errors.push('Choose at least one bottle');
  let selectedMl = 0;
  for (const b of bottles) {
    if (!b.ok) errors.push(`${b.code}: ${b.reason}`);
    else selectedMl += b.volumeMl;
  }
  const shortMl = Math.max(0, requestedMl - selectedMl);
  if (!errors.length && shortMl > 0) errors.push(`Selected ${selectedMl} mL is ${shortMl} mL short of the requested ${requestedMl} mL`);
  return { errors, selectedMl, shortMl };
}

/** Why a bottle cannot be reserved, or null when it can. */
function bottleProblem(bottle, now = new Date()) {
  if (!bottle) return 'not found';
  if (bottle.unitType !== 'Bottle') return 'only pasteurized bottles can be reserved';
  if (bottle.status === 'Reserved') return 'already reserved';
  if (bottle.status === 'Dispensed') return 'already dispensed';
  if (bottle.status !== 'Released') return 'not released';
  if (bottle.expirationDate && new Date(bottle.expirationDate) <= now) return 'expired';
  if (!(bottle.currentVolumeMl > 0)) return 'empty';
  if (bottle.allocatedVolumeMl > 0) return 'part of it is allocated elsewhere';
  return null;
}

module.exports = { CLOSED, ACTION_FROM, actionError, totalVolume, assessmentTotals, assessmentCurrent, reviewNotes, reservationCheck, bottleProblem };
