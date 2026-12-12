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

/// The normal path of a milk request, in order. "Dispensed" is not a status:
/// it is shown once the dispensing record exists on a Reserved request.
const requestPath = ['Pending', 'Reserved', 'Dispensed', 'Done'];

/// Timeline for a request: Pending, Reserved, Dispensed, Done, with dates.
/// A cancellation is shown as a failed final step.
List<TimelineStep> requestTimeline(Map<String, dynamic> r) {
  final history = asMaps(r['statusHistory']);
  final status = '${r['status']}';
  Map<String, dynamic> last(String s) => history.lastWhere((h) => h['to'] == s, orElse: () => const <String, dynamic>{});
  Map sub(String k) => r[k] is Map ? r[k] as Map : const {};
  final reservation = sub('reservation'), dispensing = sub('dispensing'), handover = sub('handover'), cancel = sub('cancellation');

  final dates = <String, DateTime?>{
    'Pending': parseDate(r['requestDate'] ?? r['createdAt']),
    'Reserved': parseDate(reservation['reservedAt']) ?? parseDate(last('Reserved')['at']),
    'Dispensed': parseDate(dispensing['releaseDate']),
    'Done': parseDate(handover['handedOverAt']) ?? parseDate(last('Done')['at']),
  };
  final reached = <String, bool>{
    'Pending': true,
    'Reserved': dates['Reserved'] != null || status == 'Reserved' || status == 'Done',
    'Dispensed': dates['Dispensed'] != null || status == 'Done',
    'Done': status == 'Done',
  };
  final canceled = status == 'Canceled';
  final steps = <TimelineStep>[];
  var currentSet = false;
  for (final s in requestPath) {
    final done = reached[s] == true;
    final current = !canceled && !done && !currentSet;
    if (current) currentSet = true;
    steps.add(TimelineStep(requestLabel(s), done: done, current: current, at: dates[s]));
  }
  if (canceled) {
    steps.add(TimelineStep(requestLabel(status),
        failed: true, at: parseDate(cancel['canceledAt']) ?? parseDate(last(status)['at']), note: cancel['reason']?.toString()));
  }
  return steps;
}

/// A plain history timeline (every entry done), for donations, batches and similar records.
/// [label] turns a status value into display text.
List<TimelineStep> historyTimeline(dynamic statusHistory, String Function(String status) label) => [
      for (final h in asMaps(statusHistory))
        TimelineStep(
          '${h['from'] != null ? '${label('${h['from']}')} → ' : ''}${label('${h['to']}')}',
          done: true,
          at: parseDate(h['at']),
          note: [if (h['by'] is Map) '${(h['by'] as Map)['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · '),
        ),
    ];
