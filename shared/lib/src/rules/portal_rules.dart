import '../api/api_client.dart';
import '../util/common.dart';
import 'request_timeline.dart';
import 'workflow_rules.dart' show donationStageHelp;

/// Donor and recipient portal rules shared by both apps. The backend computes
/// dashboard totals (GET /dashboard); these helpers classify single records the
/// same way, so lists, filters and detail views agree with the dashboard.

// ---------------------------------------------------------------- donations

// A donation's donationStage (statuses.json donationStages) is the only
// workflow field. These helpers group it for portal totals, filters and badges.

/// Display labels for every stored donation stage.
const donationStageNames = {
  'PendingPickupRequest': 'Pending pickup request',
  'PendingDonorBloodScreening': 'Pending donor blood screening',
  'DonorScreening': 'Donor screening',
  'DonorQualified': 'Donor qualified',
  'DonorDeferred': 'Donor deferred',
  'DonorDisqualified': 'Donor disqualified',
  'PendingMilkCollection': 'Pending milk collection',
  'ProcessingMilkScreening': 'Awaiting culture results',
  'ScheduledForPasteurization': 'Scheduled for pasteurization',
  'Completed': 'Completed',
  'Rejected': 'Rejected',
};

String _stageOf(Map<String, dynamic> d) => '${d['donationStage'] ?? ''}';

/// Counts toward the donated volume: every recorded donation except rejected ones.
bool donationCounts(Map<String, dynamic> d) => _stageOf(d) != 'Rejected';

/// Pasteurized and approved.
bool donationCompleted(Map<String, dynamic> d) => _stageOf(d) == 'Completed';

/// Still waiting on donor screening or moving through processing.
bool donationInProgress(Map<String, dynamic> d) => !const ['Completed', 'Rejected', 'DonorDisqualified'].contains(_stageOf(d));

/// One word for a donation's overall state, used for list filters and badges.
String donationStage(Map<String, dynamic> d) {
  final s = _stageOf(d);
  if (s == 'Rejected' || s == 'DonorDisqualified') return 'NotAccepted';
  if (s == 'Completed') return 'Completed';
  return 'InProgress';
}

const donationStageLabels = {'InProgress': 'In progress', 'Completed': 'Completed', 'NotAccepted': 'Not accepted'};

/// Sum of the volume of donations that count.
num donatedVolumeMl(Iterable<Map<String, dynamic>> donations) =>
    donations.where(donationCounts).fold<num>(0, (s, d) => s + ((d['totalVolumeMl'] as num?) ?? 0));

// Steps a collected donation passes through, in order.
const _collectedSteps = [
  ('ScheduledForPasteurization', 'Donor qualified; scheduled for pasteurization'),
  ('ProcessingMilkScreening', 'Pasteurized; awaiting culture results'),
  ('Completed', 'Approved for dispensing'),
];

/// Processing stages of one collected donation, from its donationStage.
List<TimelineStep> donationTimeline(Map<String, dynamic> d) {
  final s = _stageOf(d);
  final waiting = const ['PendingDonorBloodScreening', 'DonorScreening', 'DonorDeferred', 'DonorDisqualified'].contains(s);
  final reached = _collectedSteps.indexWhere((e) => e.$1 == s);
  return [
    const TimelineStep('Collected and stored', done: true),
    TimelineStep(
      waiting ? (donationStageNames[s] ?? s) : 'Donor screening verified',
      done: !waiting && s != 'Rejected',
      current: waiting && s != 'DonorDisqualified',
      failed: s == 'DonorDisqualified',
    ),
    for (var i = 0; i < _collectedSteps.length; i++)
      TimelineStep(_collectedSteps[i].$2, done: reached > i || s == 'Completed', current: reached == i && s != 'Completed'),
    if (s == 'Rejected') const TimelineStep('Not used', failed: true, current: true),
  ];
}

/// Tracking steps of a donor's collection request (drop-off or pickup), from
/// its stored status: submitted, staff confirmation, collector assignment
/// (pickups only), collection, completion. Rejected, cancelled and missed
/// requests end at the step where they stopped.
List<TimelineStep> collectionRequestTimeline(Map<String, dynamic> s) {
  final status = '${s['status']}';
  final pickup = s['collectionMethod'] != 'DropOff';
  const order = ['Requested', 'Scheduled', 'Assigned', 'Collected', 'Completed'];
  // Rescheduled sits at the confirmed stage.
  final reached = status == 'Rescheduled' ? 1 : order.indexOf(status);
  final stopped = const ['Rejected', 'Cancelled', 'Missed'].contains(status);
  final created = parseDate(s['createdAt']);
  final steps = <(String, int)>[
    ('Request submitted', -1),
    ('Pending staff confirmation', 0),
    (pickup ? 'Pickup schedule confirmed' : 'Drop-off schedule confirmed', 1),
    if (pickup) ('Collector assigned', 2),
    (pickup ? 'Milk collected' : 'Milk received at the post', 3),
    ('Collection completed', 4),
  ];
  final out = <TimelineStep>[
    TimelineStep(steps.first.$1, done: true, at: created),
  ];
  for (final (label, i) in steps.skip(1)) {
    if (stopped) {
      out.add(TimelineStep(label, done: i == 0));
      continue;
    }
    // Drop-offs have no assignment step; their later steps still compare by stage index.
    out.add(TimelineStep(label, done: reached > i, current: reached == i));
  }
  if (stopped) {
    out.add(TimelineStep(
      status == 'Rejected' ? 'Request not approved' : (status == 'Missed' ? 'Collection missed' : 'Request cancelled'),
      failed: true,
      current: true,
      at: parseDate(s['updatedAt']),
    ));
  }
  return out;
}

/// Dated stage changes of a donation, oldest first, from its stage history.
/// Falls back to [donationTimeline] when no history was returned.
List<TimelineStep> donationUpdates(Map<String, dynamic> d) {
  final history = asMaps(d['stageHistory']);
  if (history.isEmpty) return donationTimeline(d);
  final steps = [
    for (final h in history)
      TimelineStep(
        donationStageNames['${h['to']}'] ?? '${h['to']}',
        done: true,
        at: parseDate(h['at']),
        failed: h['to'] == 'Rejected' || h['to'] == 'DonorDisqualified',
      ),
  ];
  if (donationInProgress(d)) steps.add(TimelineStep(donationStageHelp[_stageOf(d)] ?? 'In progress', current: true));
  return steps;
}

/// Whether [date] falls inside an optional from/to range (inclusive, by day).
bool inDateRange(dynamic date, DateTime? from, DateTime? to) {
  final d = parseDate(date);
  if (d == null) return from == null && to == null;
  final day = DateTime(d.year, d.month, d.day);
  if (from != null && day.isBefore(DateTime(from.year, from.month, from.day))) return false;
  if (to != null && day.isAfter(DateTime(to.year, to.month, to.day))) return false;
  return true;
}

// ---------------------------------------------------------------- requests

/// Request groups shown on the recipient portal (same as the backend's).
const requestGroups = <String, List<String>>{
  'pending': ['Pending'],
  'reserved': ['Reserved'],
  'fulfilled': ['Done'],
  'closed': ['Canceled'],
};

const requestGroupLabels = {'pending': 'Pending', 'reserved': 'Reserved', 'fulfilled': 'Done', 'closed': 'Canceled'};

String requestGroupOf(dynamic status) =>
    requestGroups.entries.firstWhere((e) => e.value.contains('$status'), orElse: () => const MapEntry('pending', [])).key;

/// When the request was last updated: its latest status change, or its submission.
DateTime? requestLastUpdate(Map<String, dynamic> r) {
  final history = asMaps(r['statusHistory']);
  final at = history.isEmpty ? null : parseDate(history.last['at']);
  return at ?? parseDate(r['updatedAt'] ?? r['requestDate']);
}

/// When milk was handed over: completion time, if the request is completed.
DateTime? requestFulfilledAt(Map<String, dynamic> r) {
  if (r['status'] != 'Done') return null;
  final handover = r['handover'] is Map ? parseDate((r['handover'] as Map)['handedOverAt']) : null;
  if (handover != null) return handover;
  final done = asMaps(r['statusHistory']).where((h) => h['to'] == 'Done').toList();
  return done.isEmpty ? parseDate(r['updatedAt']) : parseDate(done.last['at']);
}

/// Staff remarks and instructions visible to the family, newest first.
List<({String text, DateTime? at, String status})> requestRemarks(Map<String, dynamic> r) {
  final out = <({String text, DateTime? at, String status})>[];
  for (final h in asMaps(r['statusHistory'])) {
    final note = '${h['note'] ?? ''}'.trim();
    if (note.isNotEmpty && h['from'] != null) out.add((text: note, at: parseDate(h['at']), status: '${h['to']}'));
  }
  final cancel = r['cancellation'] is Map ? r['cancellation'] as Map : const {};
  final reason = '${cancel['reason'] ?? ''}'.trim();
  if (reason.isNotEmpty && !out.any((o) => o.text == reason)) {
    out.add((text: reason, at: parseDate(cancel['canceledAt']), status: '${r['status']}'));
  }
  out.sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
  return out;
}

// ---------------------------------------------------------------- content

/// Published within the last [days] days.
bool isNewContent(Map<String, dynamic> item, {int days = 7, DateTime? now}) {
  final d = parseDate(item['publicationDate'] ?? item['createdAt']);
  return d != null && (now ?? DateTime.now()).difference(d).inDays < days;
}

/// Event registration state for readers, mirroring the backend's checks.
/// Null when the user may register; otherwise the reason they cannot.
String? eventRegistrationBlock(Map<String, dynamic> e, {DateTime? now}) {
  final t = now ?? DateTime.now();
  if (e['registered'] == true) return null;
  if (e['registrationStatus'] == 'Closed') return 'Registration is closed';
  final deadline = parseDate(e['registrationDeadline']);
  if (deadline != null && t.isAfter(deadline)) return 'The registration deadline has passed';
  if (eventPast(e, now: t)) return 'This event has already happened';
  final limit = e['participantLimit'];
  if (limit is num && ((e['registeredCount'] as num?) ?? 0) >= limit) return 'This event is full';
  return null;
}

/// Slots left, or null when the event has no limit.
int? eventSlotsLeft(Map<String, dynamic> e) {
  final limit = e['participantLimit'];
  if (limit is! num) return null;
  final left = limit.toInt() - ((e['registeredCount'] as num?)?.toInt() ?? 0);
  return left < 0 ? 0 : left;
}

/// Whether an event's day is already over.
bool eventPast(Map<String, dynamic> e, {DateTime? now}) {
  final d = parseDate(e['date']);
  final t = now ?? DateTime.now();
  return d != null && DateTime(d.year, d.month, d.day).isBefore(DateTime(t.year, t.month, t.day));
}

/// Unread notifications that point at content, keyed by the content id. Opening
/// an item marks its notification read, so "unread" follows the existing
/// notification records and needs no extra storage.
class ContentReads {
  ContentReads(this.api);
  final ApiClient api;

  final Map<String, String> _unread = {};

  bool isUnread(dynamic id) => _unread.containsKey('$id');
  int get count => _unread.length;

  /// Loads up to 100 unread notifications about [entityType] (e.g. Announcement).
  Future<void> load(String entityType) async {
    try {
      final r = await api.get('/notifications', query: {'unreadOnly': 'true', 'limit': '100'});
      _unread.clear();
      for (final n in asMaps(r.data)) {
        final link = n['link'] is Map ? n['link'] as Map : const {};
        if (link['entityType'] == entityType && link['entityId'] != null) _unread['${link['entityId']}'] = '${n['_id']}';
      }
    } catch (_) {
      // Unread markers are a convenience; lists still work without them.
    }
  }

  /// Marks the notification for this item read, if there is one.
  Future<void> markSeen(dynamic id) async {
    final nid = _unread.remove('$id');
    if (nid == null) return;
    try {
      await api.patch('/notifications/$nid/read');
    } catch (_) {
      // Retried next time the item is opened.
    }
  }
}
