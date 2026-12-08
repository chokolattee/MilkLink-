import 'package:flutter/material.dart';

import '../ui/common.dart';
import '../ui/widgets.dart' show formatDateTime;

// ---------------------------------------------------------------- Requests

const requestStatusLabels = {
  'Submitted': 'Submitted',
  'UnderReview': 'Under review',
  'ForCorrection': 'For correction',
  'Approved': 'Approved',
  'WaitingForMilkAvailability': 'Waiting for milk',
  'ForPreparation': 'For preparation',
  'ReadyForRelease': 'Ready for release',
  'ForPickupOrDelivery': 'For pickup or delivery',
  'Completed': 'Completed',
  'Rejected': 'Rejected',
  'Cancelled': 'Cancelled',
};

const closedRequestStatuses = ['Completed', 'Rejected', 'Cancelled'];

/// Statuses in which the family may still cancel (before milk is prepared).
const recipientCancellable = ['Submitted', 'UnderReview', 'ForCorrection', 'WaitingForMilkAvailability', 'Approved'];

String requestLabel(dynamic s) => requestStatusLabels['$s'] ?? '$s';

/// Inpatient requests need a facility and ward. Mirrors the backend validator.
String? requestFormError({required String type, required String quantity, String facility = '', String ward = ''}) {
  final q = num.tryParse(quantity.trim());
  if (q == null || q <= 0) return 'Enter the requested quantity in mL';
  if (type == 'Inpatient' && (facility.trim().isEmpty || ward.trim().isEmpty)) return 'Inpatient requests need the facility and ward';
  return null;
}

// -------------------------------------------------------------- Collection

const bloodSampleStatuses = {
  'Pending': 'Pending',
  'Collected': 'Collected',
  'Submitted': 'Submitted',
  'NotRequired': 'Not required',
};

/// One bag row in the collection form. Each bag is measured individually.
class BagEntry {
  final volume = TextEditingController();
  final label = TextEditingController();
  String? childId;

  void dispose() {
    volume.dispose();
    label.dispose();
  }

  Map<String, dynamic> toJson() => {
        'volumeMl': num.parse(volume.text.trim()),
        if (childId != null) 'childId': childId,
        if (label.text.trim().isNotEmpty) 'label': label.text.trim(),
      };
}

/// Bag volume must be a number greater than 0.
String? bagVolumeError(String? v) {
  final n = num.tryParse((v ?? '').trim());
  if (n == null) return 'Enter the measured volume';
  if (n <= 0) return 'Must be greater than 0';
  if (n > 5000) return 'Check the volume';
  return null;
}

// ----------------------------------------------------------------- Storage

const storageStatusLabels = {
  'PendingScreening': 'Pending screening',
  'Quarantine': 'Quarantine',
  'AwaitingPasteurization': 'Awaiting pasteurization',
  'Processing': 'Processing',
  'PendingApproval': 'Pending approval',
  'Released': 'Released',
  'Expired': 'Expired',
  'Disposed': 'Disposed',
};

/// Same rules as backend utils/transferRules.js. The backend re-checks them.
const storageTransitions = <String, List<String>>{
  'PendingScreening': ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Disposed'],
  'Quarantine': ['Quarantine', 'AwaitingPasteurization', 'Disposed'],
  'AwaitingPasteurization': ['AwaitingPasteurization', 'Quarantine', 'Disposed'],
  'PendingApproval': ['PendingApproval'],
  'Released': ['Released', 'Quarantine', 'Disposed'],
  'Expired': ['Disposed'],
};

/// Target statuses allowed for every selected item.
List<String> commonTargets(Iterable<String> fromStatuses) {
  final sets = fromStatuses.map((s) => (storageTransitions[s] ?? const <String>[]).toSet()).toList();
  if (sets.isEmpty) return const [];
  return sets.reduce((a, b) => a.intersection(b)).toList();
}

const storageUnitPurposes = ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General'];

// ----------------------------------------------------------------- Batches

const maxBottles = 46;
const maxBottleMl = 250;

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

/// A bottle being planned: whole bags poured in, measured fill volume.
class PlannedBottle {
  PlannedBottle(this.bags, this.volumeMl);
  final List<Map<String, dynamic>> bags;
  num volumeMl;

  num get poured => bags.fold<num>(0, (s, b) => s + ((b['currentVolumeMl'] as num?) ?? 0));
}

/// Client-side copy of backend utils/batchRules.js bottlePlanErrors. The backend re-checks.
List<String> plannedBottleErrors(List<PlannedBottle> bottles) {
  final errors = <String>[];
  if (bottles.isEmpty) errors.add('Add at least one bottle');
  if (bottles.length > maxBottles) errors.add('A batch holds at most $maxBottles bottles');
  for (var i = 0; i < bottles.length; i++) {
    final b = bottles[i];
    if (b.volumeMl <= 0) errors.add('Bottle ${i + 1}: volume must be greater than 0');
    if (b.volumeMl > maxBottleMl) errors.add('Bottle ${i + 1}: at most $maxBottleMl mL');
    if (b.volumeMl > b.poured) errors.add('Bottle ${i + 1}: volume is more than its bags hold');
  }
  return errors;
}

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
