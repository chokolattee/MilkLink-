// Allowed raw-milk status moves in Phase 5. Later phases (pasteurization,
// distribution) add their own transitions. Kept free of DB imports for unit tests.
const TRANSITIONS = {
  PendingScreening: ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Disposed'],
  Quarantine: ['Quarantine', 'AwaitingPasteurization', 'Disposed'],
  AwaitingPasteurization: ['AwaitingPasteurization', 'Quarantine', 'Disposed'],
  // Phase 6: pasteurized bottles can change freezer; expired or doubtful milk is set aside.
  PendingApproval: ['PendingApproval'],
  Released: ['Released', 'Quarantine', 'Disposed'],
  Expired: ['Disposed'],
};

/** Returns an error message, or null when the move is allowed. */
function transitionError(from, to, { screeningStatus, hasUnit, remarks }) {
  const allowed = TRANSITIONS[from];
  if (!allowed) return `Items with status ${from} cannot be transferred here`;
  if (!allowed.includes(to)) return `Cannot move from ${from} to ${to}`;
  if (to === 'AwaitingPasteurization' && screeningStatus !== 'Cleared') return 'Donor screening must be Cleared before moving milk to awaiting pasteurization';
  if (to === 'Disposed' && !remarks) return 'Remarks are required for disposal';
  if (to !== 'Disposed' && !hasUnit) return 'Choose a destination storage unit';
  return null;
}

module.exports = { TRANSITIONS, transitionError };
