import '../util/common.dart';
import 'operation_rules.dart' show requestLabel;

/// One step of a progress timeline. Each app draws it its own way
/// (a side panel on the website, a vertical card list on mobile).
class TimelineStep {
  const TimelineStep(this.label, {this.done = false, this.current = false, this.at, this.note, this.failed = false});
  final String label;
  final bool done;
  final bool current;
  final bool failed;
  final DateTime? at;
  final String? note;
}

/// Supporting document kinds of a milk request (multipart field `kind` on
/// `POST /requests/:id/documents`), with their labels.
const requestDocumentKinds = {'prescription': 'Prescription', 'clinicalAbstract': 'Clinical abstract', 'others': 'Other documents'};

/// The normal path of a milk request, in order.
const requestPath = ['Submitted', 'UnderReview', 'Approved', 'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery', 'Completed'];

/// Timeline for a request: the normal path, with the dates it reached each step.
/// Corrections, waiting for milk, rejection and cancellation are shown where they happened.
List<TimelineStep> requestTimeline(Map<String, dynamic> r) {
  final history = asMaps(r['statusHistory']);
  final status = '${r['status']}';
  Map<String, dynamic> last(String s) => history.lastWhere((h) => h['to'] == s, orElse: () => const <String, dynamic>{});
  DateTime? reached(String s) => parseDate(last(s)['at']);
  String? noteFor(String s) => last(s)['note']?.toString();

  final idx = requestPath.indexOf(status);
  final steps = <TimelineStep>[];
  final ended = status == 'Rejected' || status == 'Cancelled';
  // Furthest normal step reached, from history (so a rejection after approval shows approval as done).
  var furthest = idx;
  for (final h in history) {
    final i = requestPath.indexOf('${h['to']}');
    if (i > furthest) furthest = i;
  }
  for (var i = 0; i < requestPath.length; i++) {
    final s = requestPath[i];
    steps.add(TimelineStep(
      requestLabel(s),
      done: i < furthest || (i == furthest && (status == 'Completed' || ended)),
      current: !ended && i == idx && status != 'Completed',
      at: s == 'Submitted' ? (reached(s) ?? parseDate(r['requestDate'])) : reached(s),
      note: noteFor(s),
    ));
    if (s == 'UnderReview' && history.any((h) => h['to'] == 'ForCorrection')) {
      steps.add(TimelineStep(requestLabel('ForCorrection'),
          done: status != 'ForCorrection', current: status == 'ForCorrection', at: reached('ForCorrection'), note: noteFor('ForCorrection')));
    }
    if (s == 'Approved' && (status == 'WaitingForMilkAvailability' || history.any((h) => h['to'] == 'WaitingForMilkAvailability'))) {
      steps.add(TimelineStep(requestLabel('WaitingForMilkAvailability'),
          done: status != 'WaitingForMilkAvailability', current: status == 'WaitingForMilkAvailability', at: reached('WaitingForMilkAvailability')));
    }
  }
  if (ended) steps.add(TimelineStep(requestLabel(status), failed: true, at: reached(status), note: noteFor(status)));
  return steps;
}

/// A plain history timeline (every entry done), for donations, batches and similar records.
/// [label] turns a status value into display text.
List<TimelineStep> historyTimeline(dynamic statusHistory, String Function(String status) label) => [
      for (final h in asMaps(statusHistory))
        TimelineStep(
          '${h['from'] != null ? '${label('${h['from']}')} â†’ ' : ''}${label('${h['to']}')}',
          done: true,
          at: parseDate(h['at']),
          note: [if (h['by'] is Map) '${(h['by'] as Map)['fullName']}', if (h['note'] != null) '${h['note']}'].join(' Â· '),
        ),
    ];
