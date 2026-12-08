// Pure batch rules (no DB imports) so they can be unit-tested.
const MAX_BOTTLES = 46;
const MAX_BOTTLE_ML = 250;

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
 * Checks a bottle plan. `bags` maps inventoryId -> { volumeMl, eligible, reason }.
 * Each bag goes whole into exactly one bottle. The bottle volume is the measured
 * fill volume, which cannot exceed the bags poured into it.
 */
function bottlePlanErrors(bottles, bags) {
  const errors = [];
  if (!Array.isArray(bottles) || bottles.length === 0) errors.push('Add at least one bottle');
  if (bottles.length > MAX_BOTTLES) errors.push(`A batch holds at most ${MAX_BOTTLES} bottles`);
  const seen = new Set();
  bottles.forEach((b, i) => {
    const n = i + 1;
    if (!(b.volumeMl > 0)) errors.push(`Bottle ${n}: volume must be greater than 0`);
    if (b.volumeMl > MAX_BOTTLE_ML) errors.push(`Bottle ${n}: at most ${MAX_BOTTLE_ML} mL`);
    if (!b.inventoryIds || b.inventoryIds.length === 0) errors.push(`Bottle ${n}: add at least one bag`);
    let poured = 0;
    for (const id of b.inventoryIds || []) {
      const key = String(id);
      if (seen.has(key)) errors.push(`Bottle ${n}: a bag is used more than once`);
      seen.add(key);
      const bag = bags[key];
      if (!bag) {
        errors.push(`Bottle ${n}: bag not found`);
        continue;
      }
      if (!bag.eligible) errors.push(`Bottle ${n}: ${bag.reason}`);
      poured += bag.volumeMl;
    }
    if (b.volumeMl > poured + 1e-9) errors.push(`Bottle ${n}: volume is more than its bags hold (${poured} mL)`);
  });
  return errors;
}

module.exports = { MAX_BOTTLES, MAX_BOTTLE_ML, STEPS, nextStatus, bottlePlanErrors };
