import 'package:flutter/material.dart';

import '../util/common.dart';

// ---------------------------------------------------------------- Requests

/// TCHMB request workflow: Pending, then Reserved (Stage D batch volume allocated), then
/// Done (handover signed). Canceled can happen from Pending or Reserved.
const requestStatusLabels = {
  'Pending': 'Pending',
  'Reserved': 'Reserved',
  'Done': 'Done',
  'Canceled': 'Canceled',
};

const closedRequestStatuses = ['Done', 'Canceled'];

/// Only admins cancel requests; families cannot.
const recipientCancellable = <String>[];

String requestLabel(dynamic s) => requestStatusLabels['$s'] ?? '$s';

/// Total requested volume = daily volume × number of days.
num requestTotalMl(dynamic daily, dynamic days) {
  final d = num.tryParse('${daily ?? ''}') ?? 0;
  final n = num.tryParse('${days ?? ''}') ?? 0;
  return d > 0 && n > 0 ? d * n : 0;
}

/// Frequencies of the milk requirement entered at application approval.
const milkFrequencyLabels = {'PerDay': 'Per day', 'PerFeeding': 'Per feeding', 'Other': 'Other'};

/// Daily and total milk requirement in mL, mirroring the backend
/// `assessmentTotals`: per day = volume; per feeding = volume × feedings a day;
/// other = the equivalent daily volume entered. Total = daily × days.
({num? dailyMl, num? totalMl}) milkAssessmentTotals({
  required num? volume,
  required String unit,
  required String frequency,
  num? feedingsPerDay,
  num? dailyVolumeMl,
  num? days,
}) {
  final ml = volume != null && volume > 0 ? (unit == 'L' ? volume * 1000 : volume) : null;
  num? daily;
  if (frequency == 'PerDay') daily = ml;
  if (frequency == 'PerFeeding') daily = ml != null && (feedingsPerDay ?? 0) > 0 ? ml * feedingsPerDay! : null;
  if (frequency == 'Other') daily = (dailyVolumeMl ?? 0) > 0 ? dailyVolumeMl : null;
  daily = daily?.round();
  final total = daily != null && (days ?? 0) > 0 ? (daily * days!).round() : null;
  return (dailyMl: daily, totalMl: total);
}

/// One-line milk requirement, e.g. "30 mL per feeding × 8 feedings a day for 10 days".
String milkRequirementText(Map<String, dynamic> a) {
  if (a['volume'] == null) return a['assessedQuantityMl'] == null ? '—' : '${a['assessedQuantityMl']} mL total';
  final freq = switch ('${a['frequency']}') {
    'PerDay' => 'per day',
    'PerFeeding' => 'per feeding × ${a['feedingsPerDay'] ?? '?'} feedings a day',
    _ => '(${a['frequencyOther'] ?? 'other'}; ${a['dailyVolumeMl'] ?? '?'} mL a day)',
  };
  return '${a['volume']} ${a['volumeUnit'] ?? 'mL'} $freq for ${a['durationDays'] ?? '?'} days';
}

/// Client-side copy of backend requestRules.reservationCheck for volumes picked
/// from approved (Stage D) batches. picks: batchId -> mL; available: batchId -> mL left.
/// The backend re-checks every value inside its transaction.
List<String> reservationErrors(Map<String, num> picks, Map<String, num> available, num requestedMl) {
  final errors = <String>[];
  final chosen = picks.entries.where((e) => e.value > 0).toList();
  if (chosen.isEmpty) errors.add('Choose at least one approved batch');
  num total = 0;
  for (final e in chosen) {
    final left = available[e.key] ?? 0;
    if (e.value > left) errors.add('Only $left mL left in one of the chosen batches');
    total += e.value;
  }
  if (errors.isEmpty && total < requestedMl) errors.add('Selected $total mL is ${requestedMl - total} mL short of the requested $requestedMl mL');
  if (errors.isEmpty && total > requestedMl) errors.add('Selected $total mL is more than the requested $requestedMl mL');
  return errors;
}

/// Mirrors the backend validator for a new request.
String? requestFormError({required String type, required String daily, required String days, String facility = '', String ward = ''}) {
  final q = num.tryParse(daily.trim());
  if (q == null || q <= 0) return 'Enter the daily volume in mL';
  if (q > 5000) return 'Daily volume must be at most 5000 mL';
  final n = int.tryParse(days.trim());
  if (n == null || n < 1 || n > 90) return 'Enter the number of days (1 to 90)';
  if (type == 'Inpatient' && (facility.trim().isEmpty || ward.trim().isEmpty)) return 'Inpatient requests need the facility and ward';
  return null;
}

// -------------------------------------------------------------- Collection

/// How donated milk reaches the milk bank. Keys match backend collectionMethods.
const collectionMethodLabels = {
  'DropOff': 'Drop-off at a collection post',
  'Pickup': 'Hospital pickup',
};

String collectionMethodOf(Map<String, dynamic> schedule) => schedule['collectionMethod'] == 'DropOff' ? 'DropOff' : 'Pickup';

/// Private donors are offered hospital pickup first, so they need not visit a barangay post.
String defaultCollectionMethod(String? donorType) => donorType == 'Private' ? 'Pickup' : 'DropOff';

/// Mirrors the backend checks for a donor's collection request.
/// Suggested labels for a saved pickup address.
const pickupAddressLabels = ['Home', 'Work', 'Other'];

/// One-line pickup address: house no., street, barangay, city.
String pickupAddressLine(Map<String, dynamic> a) =>
    [a['houseNumber'], a['street'], a['barangay'], a['city']].map((x) => '${x ?? ''}'.trim()).where((x) => x.isNotEmpty).join(', ');

/// First problem with a pickup address entry, or null when it is complete.
/// Mirrors the backend rule in `addressValidators.js`.
String? pickupAddressError(Map<String, dynamic> a) {
  String t(String k) => '${a[k] ?? ''}'.trim();
  if (t('contactPerson').isEmpty) return 'Enter the contact person';
  final phone = t('contactNumber').replaceAll(RegExp(r'[\s()-]'), '');
  if (!RegExp(r'^(\+63|0)\d{9,10}$').hasMatch(phone)) return 'Enter a valid Philippine contact number';
  if (t('street').isEmpty) return 'Enter the street';
  if (t('barangay').isEmpty) return 'Enter the barangay';
  if (t('city').isEmpty) return 'Enter the city';
  return null;
}

String? collectionRequestError({
  required String method,
  required DateTime? at,
  String? outpost,
  String address = '',
  String contact = '',
}) {
  if (at == null) return method == 'DropOff' ? 'Choose your drop-off date and time' : 'Choose your preferred pickup date and time';
  if (!at.isAfter(DateTime.now())) return 'Choose a future date and time';
  if (method == 'DropOff' && (outpost == null || outpost.isEmpty)) return 'Choose a collection post';
  if (method == 'Pickup') {
    if (address.trim().length < 10) return 'Enter your complete pickup address (house no., street, barangay)';
    if (contact.trim().length < 7) return 'Enter a contact number for the collection team';
  }
  return null;
}

/// One line describing a collection post: barangay/address, days and hours, contact.
String outpostDetails(Map<String, dynamic> o) {
  final days = ((o['operatingDays'] as List?) ?? const []).join(', ');
  final hours = [days, o['operatingHours'] ?? ''].where((x) => '$x'.isNotEmpty).join(' ');
  return [o['address'] ?? o['barangay'], hours, o['contactNumber']].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
}

/// Collection request statuses in workflow order (stored values; see statusLabel for display).
const scheduleStatusFlow = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled', 'Collected', 'Completed', 'Rejected', 'Cancelled', 'Missed'];

const bloodSampleStatuses = {
  'Pending': 'Pending',
  'Collected': 'Collected',
  'Submitted': 'Submitted',
  'NotRequired': 'Not required',
};

// ----------------------------------------------------------------- Storage

/// Display names of the four inventory stages (statuses.json milkStages), the
/// only inventory classification. Each donation record is in exactly one.
const milkStageLabels = {
  'RawAwaitingDonorScreening': 'A · Raw milk awaiting donor screening',
  'RawForPasteurization': 'B · Raw milk for pasteurization',
  'PasteurizedAwaitingCulture': 'C · Pasteurized, awaiting culturing results',
  'PasteurizedForDispensing': 'D · Pasteurized, for dispensing',
};

String milkStageLabel(dynamic s) => milkStageLabels['$s'] ?? (s == null ? '—' : '$s');

/// Whether a donation record is still held (statuses.json inventoryStates).
const inventoryStateLabels = {
  'InStock': 'In stock',
  'Discarded': 'Discarded',
  'Depleted': 'Fully dispensed',
};

String inventoryStateLabel(dynamic s) => inventoryStateLabels['$s'] ?? '$s';

/// Fridge types (statuses.json storageTypes): raw donations (A, B) or pasteurized batches (C, D).
const storageTypeLabels = {'Unpasteurized': 'Unpasteurized (raw donations)', 'Pasteurized': 'Pasteurized (batches)'};

/// Donation volume must be a number greater than 0.
String? donationVolumeError(String? v) {
  final n = num.tryParse((v ?? '').trim());
  if (n == null) return 'Enter the total volume';
  if (n <= 0) return 'Must be greater than 0';
  return null;
}

/// Donor reference line for inventory and batch screens: the donor code, plus
/// the name only when the server sent it (donors:view), else initials.
String donorReferenceText(dynamic donor) {
  if (donor is! Map) return '—';
  final code = '${donor['donorCode'] ?? '—'}';
  final name = [donor['firstName'], donor['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ');
  if (name.isNotEmpty) return '$code · $name';
  final masked = donor['maskedName'];
  return masked == null ? code : '$code · $masked';
}

// ----------------------------------------------------------------- Batches

const batchStatusLabels = {
  'Draft': 'Draft',
  'PrePasteurizationTesting': 'Pre-pasteurization testing',
  'Pasteurization': 'Pasteurization',
  'PostPasteurizationTesting': 'Post-pasteurization testing',
  'Cooling': 'Cooling',
  'PendingApproval': 'Pending approval',
  'Approved': 'Approved',
  'Rejected': 'Rejected',
};

/// Total of the selected whole donation records, in mL. Display only: the
/// server computes the batch total from the stored volumes.
num batchSelectionTotalMl(List<Map<String, dynamic>> donations) =>
    donations.fold<num>(0, (s, d) => s + ((d['totalVolumeMl'] as num?) ?? 0));

/// Client-side copy of backend utils/batchRules.js batchPlanErrors for the
/// selected donation records. [maxMl] is the approved limit sent by the
/// server (null = none). The backend re-checks everything.
List<String> batchSelectionErrors(List<Map<String, dynamic>> donations, {num? maxMl}) {
  final total = batchSelectionTotalMl(donations);
  return [
    if (donations.isEmpty) 'Choose at least one donation',
    for (final d in donations)
      if (d['eligible'] == false) '${d['problem'] ?? '${d['donationCode']} cannot be batched'}',
    if (maxMl != null && total > maxMl) 'A batch holds at most $maxMl mL under the approved procedure; this selection is $total mL',
  ];
}

/// Distinct donor codes of the selected donations: every mother in the batch.
List<String> batchSelectionDonors(List<Map<String, dynamic>> donations) => [
      ...{for (final d in donations) if (d['donor'] is Map && d['donor']['donorCode'] != null) '${d['donor']['donorCode']}'}
    ];

// ----------------------------------------------------------------- Reports

/// Labels for the filters a report may accept (keys match the backend).
const reportFilterLabels = {
  'facility': 'Facility',
  'outpost': 'Outpost',
  'donor': 'Donor code',
  'recipient': 'Recipient code',
  'staff': 'Staff username',
  'batch': 'Batch number',
  'status': 'Status',
};

/// Rows shown on screen. Exports always contain the full report.
const reportPreviewRows = 200;

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Builds the query for a report: the date range plus only the filters the report supports.
Map<String, String> reportQuery({
  required DateTimeRange range,
  required List<String> supported,
  required Map<String, String> values,
}) {
  return {
    'from': _day(range.start),
    'to': _day(range.end),
    for (final f in supported)
      if ((values[f] ?? '').trim().isNotEmpty) f: values[f]!.trim(),
  };
}

/// Formats a report cell the same way the exports do.
String reportCell(dynamic value, String? type) {
  if (value == null || value == '') return '';
  switch (type) {
    case 'date':
      return formatDate(parseDate(value));
    case 'datetime':
      return formatDateTime(parseDate(value));
    case 'percent':
      return value is num ? '${(value * 10).round() / 10}%' : '';
    case 'number':
      return value is num ? (value == value.roundToDouble() ? value.toInt().toString() : value.toString()) : '$value';
    default:
      return '$value';
  }
}
