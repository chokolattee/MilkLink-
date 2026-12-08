/// Application statuses, in review order.
const applicationStatuses = ['Submitted', 'UnderReview', 'ForCorrection', 'Approved', 'Rejected'];

/// Allowed review decisions from each status. Mirrors backend
/// services/applicationCommon.js TRANSITIONS.
const applicationTransitions = <String, List<String>>{
  'Submitted': ['UnderReview', 'ForCorrection', 'Approved', 'Rejected'],
  'UnderReview': ['ForCorrection', 'Approved', 'Rejected'],
  'ForCorrection': ['UnderReview', 'Rejected'],
  'Approved': [],
  'Rejected': [],
};

/// Decisions other than approval or starting review need a written reason.
bool applicationDecisionNeedsReason(String status) => status != 'Approved' && status != 'UnderReview';
