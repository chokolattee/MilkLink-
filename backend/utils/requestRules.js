// Pure rules for milk requests (no DB imports) so they can be unit-tested.

const CLOSED = ['Completed', 'Rejected', 'Cancelled'];

// action -> allowed current statuses
const ACTION_FROM = {
  startReview: ['Submitted'],
  correction: ['Submitted', 'UnderReview'],
  resubmit: ['ForCorrection'],
  reject: ['Submitted', 'UnderReview', 'WaitingForMilkAvailability'],
  approve: ['Submitted', 'UnderReview'],
  recheck: ['WaitingForMilkAvailability'],
  allocate: ['Approved'],
  deallocate: ['ForPreparation', 'ReadyForRelease'],
  prepare: ['ForPreparation'],
  dispense: ['ReadyForRelease'],
  complete: ['ForPickupOrDelivery'],
  cancel: ['Submitted', 'UnderReview', 'ForCorrection', 'Approved', 'WaitingForMilkAvailability', 'ForPreparation', 'ReadyForRelease'],
};

function actionError(action, status) {
  const from = ACTION_FROM[action];
  if (!from) return `Unknown action ${action}`;
  return from.includes(status) ? null : `Cannot ${action} a request that is ${status}`;
}

/** Whether an assessment covers the given date. */
function assessmentCurrent(assessment, now = new Date()) {
  if (!assessment || assessment.assessedQuantityMl == null) return false;
  if (assessment.periodStart && new Date(assessment.periodStart) > now) return false;
  if (assessment.periodEnd && new Date(assessment.periodEnd) < now) return false;
  return true;
}

/**
 * Validation report shown to reviewers. `blocking` problems stop approval;
 * `warnings` are for the reviewer to judge.
 */
function validateRequest({ request, assessment, availableMl, hasPrescription, now = new Date() }) {
  const blocking = [];
  const warnings = [];
  if (!assessmentCurrent(assessment, now)) blocking.push('The recipient has no current assessment');
  else if (request.requestedQuantityMl > assessment.assessedQuantityMl) {
    warnings.push(`Requested ${request.requestedQuantityMl} mL is more than the assessed ${assessment.assessedQuantityMl} mL`);
  }
  if (!hasPrescription) warnings.push('No prescription is attached');
  if (request.requestType === 'Inpatient' && (!request.facility || !request.ward)) blocking.push('Inpatient requests need the facility and ward');
  if (availableMl < request.requestedQuantityMl) warnings.push(`Only ${availableMl} mL of released milk is available`);
  return { blocking, warnings, availableMl };
}

/**
 * Approval outcome. Returns { status } or { error }.
 * Enough stock -> Approved. Not enough -> WaitingForMilkAvailability if the
 * family is willing to wait, otherwise the reviewer must lower the quantity or reject.
 */
function decideApproval({ approvedQuantityMl, assessedQuantityMl, availableMl, willingToWait }) {
  if (!(approvedQuantityMl > 0)) return { error: 'Approved quantity must be greater than 0' };
  if (assessedQuantityMl != null && approvedQuantityMl > assessedQuantityMl) {
    return { error: `Approved quantity cannot exceed the assessed ${assessedQuantityMl} mL` };
  }
  if (availableMl >= approvedQuantityMl) return { status: 'Approved' };
  if (willingToWait) return { status: 'WaitingForMilkAvailability' };
  return { error: `Only ${availableMl} mL is available. Lower the quantity, or reject the request.` };
}

/** Checks an allocation plan. items: [{ quantityMl, availableMl, ok, reason, code }]. */
function allocationErrors(items, approvedQuantityMl) {
  const errors = [];
  if (!items.length) errors.push('Choose at least one bottle');
  let total = 0;
  for (const i of items) {
    if (!i.ok) errors.push(`${i.code}: ${i.reason}`);
    if (!(i.quantityMl > 0)) errors.push(`${i.code}: quantity must be greater than 0`);
    if (i.quantityMl > i.availableMl) errors.push(`${i.code}: only ${i.availableMl} mL available`);
    total += i.quantityMl;
  }
  if (total > approvedQuantityMl) errors.push(`Allocated ${total} mL is more than the approved ${approvedQuantityMl} mL`);
  return errors;
}

/** First-expiring-first-out suggestion. bottles: [{ id, availableMl, expirationDate }]. */
function suggestAllocation(bottles, quantityMl) {
  const sorted = [...bottles].sort((a, b) => new Date(a.expirationDate) - new Date(b.expirationDate));
  const plan = [];
  let left = quantityMl;
  for (const b of sorted) {
    if (left <= 0) break;
    const take = Math.min(b.availableMl, left);
    if (take > 0) {
      plan.push({ inventoryId: b.id, quantityMl: take });
      left -= take;
    }
  }
  return { plan, shortMl: Math.max(0, left) };
}

module.exports = { CLOSED, ACTION_FROM, actionError, assessmentCurrent, validateRequest, decideApproval, allocationErrors, suggestAllocation };
