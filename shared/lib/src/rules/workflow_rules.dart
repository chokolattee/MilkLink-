// Donor screening, donation stages, milk storage stages, expiration and
// first-time recipient requirements. Mirrors backend/utils/workflowRules.js and
// shared/contracts/statuses.json; the backend enforces every rule.

/// Laboratory result values (statuses.json labResults). Encoded manually by staff.
const labResults = ['Pending', 'Passed', 'Failed'];

/// Donor screening decisions, in display order.
const donorScreeningStatuses = ['Pending', 'Qualified', 'TemporarilyDeferred', 'PermanentlyDeferred', 'Disqualified'];

/// Decisions that need remarks (the reason for the decision).
const screeningRemarksRequired = {'TemporarilyDeferred', 'PermanentlyDeferred', 'Disqualified'};

/// Error text for a screening decision, or null when it can be saved.
String? screeningDecisionError(String status, String? remarks) {
  if (!donorScreeningStatuses.contains(status)) return 'Choose a screening status';
  if (screeningRemarksRequired.contains(status) && (remarks ?? '').trim().isEmpty) {
    return 'Enter the remarks or reason for this decision';
  }
  return null;
}

/// Blood screening tests listed on the MilkLink entry forms. Hepatitis was
/// removed from the forms; the approved clinical protocol is unchanged and
/// staff can still record any other test result.
const screeningFormTests = ['HIV', 'Syphilis (RPR/VDRL)'];

/// Donors whose screening is Pending or Qualified may request pickups.
bool canRequestPickup(Map<String, dynamic>? donor) =>
    donor != null &&
    donor['verificationStatus'] == 'Verified' &&
    (donor['eligibilityStatus'] == 'Pending' || donor['eligibilityStatus'] == 'Qualified') &&
    (donor['postpartumEligibility'] is! Map || (donor['postpartumEligibility'] as Map)['eligible'] == true ||
        (donor['postpartumEligibility'] as Map)['unknown'] == true);

/// Postpartum eligibility line from the server's `postpartumEligibility`.
({bool eligible, bool unknown, String text}) postpartumSummary(dynamic p) {
  if (p is! Map) return (eligible: false, unknown: true, text: 'Not checked');
  final unknown = p['unknown'] == true;
  final eligible = p['eligible'] == true;
  if (unknown) return (eligible: false, unknown: true, text: '${p['reason'] ?? 'No child date of birth is recorded.'}');
  final until = DateTime.tryParse('${p['eligibleUntil']}')?.toLocal();
  final untilText = until == null ? '' : '${until.year}-${until.month.toString().padLeft(2, '0')}-${until.day.toString().padLeft(2, '0')}';
  return (
    eligible: eligible,
    unknown: false,
    text: eligible ? 'Within the postpartum period (until $untilText)' : '${p['reason'] ?? 'Past the postpartum period'}',
  );
}

// ----------------------------------------------------------------- Volume

const volumeUnits = ['mL', 'L'];

/// Total volume must be a number greater than 0.
String? totalVolumeError(String? v) {
  final n = num.tryParse((v ?? '').trim());
  if (n == null) return 'Enter the total donated volume';
  if (n <= 0) return 'Must be greater than 0';
  if (n > 100000) return 'Check the volume';
  return null;
}

num? toMl(num? volume, String unit) => volume == null ? null : (unit == 'L' ? volume * 1000 : volume);

/// "1.2 L" as entered, or "350 mL" for older records.
String donationVolumeText(Map<String, dynamic> d) {
  if (d['totalVolume'] != null) return '${d['totalVolume']} ${d['volumeUnit'] ?? 'mL'}';
  return '${d['totalVolumeMl'] ?? 0} mL';
}

// ----------------------------------------------------------------- Stages

/// Donor-facing donation workflow stages, in order (statuses.json donationStages).
const donationStageOrder = [
  'PendingPickupRequest',
  'PendingDonorBloodScreening',
  'DonorScreening',
  'DonorQualified',
  'PendingMilkCollection',
  'ProcessingMilkScreening',
  'ScheduledForPasteurization',
  'Completed',
];

const donationStageHelp = {
  'PendingPickupRequest': 'Your pickup request is waiting for milk bank review.',
  'PendingDonorBloodScreening': 'Your blood screening results have not been recorded yet.',
  'DonorScreening': 'Milk bank staff are reviewing your blood screening.',
  'DonorQualified': 'You are qualified to donate.',
  'DonorDeferred': 'Your donation is deferred. See the remarks from the milk bank.',
  'DonorDisqualified': 'You cannot donate at this time. See the remarks from the milk bank.',
  'PendingMilkCollection': 'Waiting for your milk to be collected and received.',
  'ProcessingMilkScreening': 'Your milk is being processed and screened.',
  'ScheduledForPasteurization': 'Your milk is scheduled for pasteurization.',
  'Completed': 'Your milk was pasteurized and approved. Thank you!',
  'Rejected': 'This donation could not be used or the request was not approved.',
};

/// Inventory stages A-D (statuses.json milkStages), applied to each donation record.
const milkStages = ['RawAwaitingDonorScreening', 'RawForPasteurization', 'PasteurizedAwaitingCulture', 'PasteurizedForDispensing'];

const milkStageLetters = {
  'RawAwaitingDonorScreening': 'A',
  'RawForPasteurization': 'B',
  'PasteurizedAwaitingCulture': 'C',
  'PasteurizedForDispensing': 'D',
};

/// Only stage D may be dispensed, and never once expired.
bool dispensableStage(String? stage) => stage == 'PasteurizedForDispensing';

/// "12 days left", "Near expiration: 2 days left", "Expired" or "" from the server's `shelfLife`.
String shelfLifeText(dynamic s) {
  if (s is! Map) return '';
  switch (s['state']) {
    case 'Expired':
      return 'Expired';
    case 'NearExpiration':
      return 'Near expiration: ${s['daysRemaining']} day(s) left';
    case 'Ok':
      return '${s['daysRemaining']} day(s) left';
    default:
      return '';
  }
}

// ----------------------------------------------------------------- Recipient requirements

/// First-time recipient requirements (statuses.json recipientRequirementDocuments).
const recipientRequirementLabels = {
  'clinicalAbstract': 'Clinical Abstract',
  'prescription': 'Prescription',
  'counseling': 'Counseling Documentation',
};

/// Labels of requirements not yet Verified on a first-time application.
List<String> missingRequirements(Map<String, dynamic> app) {
  if (app['isFirstTime'] == false) return const [];
  final req = app['requirements'];
  if (req is! Map) return recipientRequirementLabels.values.toList();
  return [
    for (final e in recipientRequirementLabels.entries)
      if ((req[e.key] is Map ? req[e.key]['status'] : null) != 'Verified') e.value,
  ];
}

// ----------------------------------------------------------------- Profile QR

const profileQrPrefix = 'milklink:profile:';

/// True when a scanned value looks like a MilkLink profile code (no personal data inside).
bool isProfileQr(String value) => RegExp(r'^milklink:profile:[A-Za-z0-9_-]{32}$').hasMatch(value.trim());

const batchQrPrefix = 'milklink:batch:';

/// True when a scanned value looks like a MilkLink milk batch code (no id or batch data inside).
bool isBatchQr(String value) => RegExp(r'^milklink:batch:[A-Za-z0-9_-]{32}$').hasMatch(value.trim());

const donationQrPrefix = 'milklink:donation:';

/// True when a scanned value looks like a MilkLink donation code (no id or donor data inside).
bool isDonationQr(String value) => RegExp(r'^milklink:donation:[A-Za-z0-9_-]{32}$').hasMatch(value.trim());
