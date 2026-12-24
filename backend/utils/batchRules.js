// Pure batch rules (no DB imports) so they can be unit-tested.
//
// A batch is made of whole donation records chosen by staff. A donation is
// never split between batches and its volume is never divided into bags or
// bottles: the batch total is the sum of its donations' actual collected volumes.

// step -> { from, outcomes: { outcome: nextStatus } }
const STEPS = {
  start: { from: 'Draft', outcomes: { Started: 'PrePasteurizationTesting' } },
  pre: { from: 'PrePasteurizationTesting', outcomes: { Passed: 'Pasteurization', Failed: 'Rejected' } },
  pasteurization: { from: 'Pasteurization', outcomes: { Completed: 'PostPasteurizationTesting', Failed: 'Rejected' } },
  post: { from: 'PostPasteurizationTesting', outcomes: { Passed: 'Cooling', Failed: 'Rejected' } },
  cooling: { from: 'Cooling', outcomes: { Completed: 'PendingApproval', Failed: 'Rejected' } },
  approval: { from: 'PendingApproval', outcomes: { Approved: 'Approved', Rejected: 'Rejected' } },
};

/** Returns { next } or { error }. */
function nextStatus(current, step, outcome) {
  const rule = STEPS[step];
  if (!rule) return { error: `Unknown step ${step}` };
  if (current !== rule.from) return { error: `This step needs the batch to be ${rule.from}, but it is ${current}` };
  const next = rule.outcomes[outcome];
  if (!next) return { error: `Invalid outcome ${outcome} for ${step}` };
  return { next };
}

/**
 * Checks the donations chosen for a batch. `donations` maps donationId ->
 * { volumeMl, problem } (problem is null when the donation may be batched).
 * `maxMl` is the approved batch limit, or null for none.
 * Returns { errors, totalMl }.
 */
function batchPlanErrors(donationIds, donations, maxMl = null) {
  const errors = [];
  if (!Array.isArray(donationIds) || donationIds.length === 0) errors.push('Choose at least one donation');
  if (new Set((donationIds || []).map(String)).size !== (donationIds || []).length) errors.push('A donation is chosen twice');
  let totalMl = 0;
  for (const id of donationIds || []) {
    const d = donations[String(id)];
    if (!d) {
      errors.push('A chosen donation was not found');
      continue;
    }
    if (d.problem) errors.push(d.problem);
    totalMl += d.volumeMl;
  }
  totalMl = Math.round(totalMl * 100) / 100;
  if (maxMl && totalMl > maxMl) errors.push(`A batch holds at most ${maxMl} mL under the approved procedure; this selection is ${totalMl} mL`);
  return { errors, totalMl };
}

/** Sum of the donations' actual collected volumes, in mL (never a client-sent total). */
function batchTotalMl(donations) {
  return Math.round((donations || []).reduce((s, d) => s + (Number(d.totalVolumeMl) || 0), 0) * 100) / 100;
}

/** Distinct donor ids of the donations, in first-seen order: every mother in the batch. */
function donorsOf(donations) {
  const seen = new Set();
  const out = [];
  for (const d of donations || []) {
    const id = d.donor && d.donor._id ? d.donor._id : d.donor;
    if (id && !seen.has(String(id))) {
      seen.add(String(id));
      out.push(id);
    }
  }
  return out;
}

module.exports = { STEPS, nextStatus, batchPlanErrors, batchTotalMl, donorsOf };
