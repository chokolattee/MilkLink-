import '../util/common.dart';

/// Content types, audiences and text helpers used by both apps.
/// Presentation (cards, dialogs, editors) lives in each app.
const contentTypes = {'announcements': 'Announcements', 'articles': 'Articles', 'events': 'Events'};

/// Audience options, in display order. The backend decides who may read what;
/// these descriptions only explain the choice to content managers.
const contentAudiences = ['Public', 'All', 'Donor', 'Recipient', 'Staff', 'Admin'];
const contentAudienceDescriptions = {
  'Public': 'Anyone visiting the MilkLink website, without logging in.',
  'All': 'Every signed-in account: donors, recipients, staff and admins. Add Public to include visitors.',
  'Donor': 'Signed-in donor accounts only.',
  'Recipient': 'Signed-in recipient accounts only.',
  'Staff': 'Signed-in staff accounts (admins also see it).',
  'Admin': 'Admin and SuperAdmin accounts only.',
};

String? coverUrl(Map<String, dynamic> item) {
  final c = item['coverImage'];
  return c is Map ? c['secureUrl']?.toString() : null;
}

/// Gallery images of a content item (populated File records), in order.
/// Items saved before galleries existed have none.
List<({String id, String url})> contentImages(Map<String, dynamic> item) => [
      for (final f in (item['images'] as List?) ?? const [])
        if (f is Map && f['secureUrl'] != null) (id: '${f['_id'] ?? f['id']}', url: '${f['secureUrl']}'),
    ];

/// Most gallery images one item may hold (the backend checks again).
const maxContentImages = 20;

/// "Upcoming", "Today" or "Past" for an event, by its date (local day).
String eventStatus(Map<String, dynamic> e, {DateTime? now}) {
  final d = parseDate(e['date'])?.toLocal();
  if (d == null) return 'Upcoming';
  final n = now ?? DateTime.now();
  final day = DateTime(d.year, d.month, d.day);
  final today = DateTime(n.year, n.month, n.day);
  if (day.isAtSameMomentAs(today)) return 'Today';
  return day.isAfter(today) ? 'Upcoming' : 'Past';
}

/// Event time range, e.g. "09:00–11:30", or just the start time.
String eventTimes(Map<String, dynamic> e) {
  final start = e['time']?.toString();
  final end = e['endTime']?.toString();
  if (start == null || start.isEmpty) return '';
  return end == null || end.isEmpty ? start : '$start–$end';
}

/// One line describing when and where an event happens.
String eventWhen(Map<String, dynamic> e) {
  final t = eventTimes(e);
  return '${formatDate(parseDate(e['date']))}${t.isNotEmpty ? ' $t' : ''} · ${e['venue'] ?? ''}';
}

/// Text summary of event capacity, e.g. "12 / 30 registered".
String eventCapacity(Map<String, dynamic> e) {
  final n = e['registeredCount'] ?? 0;
  final limit = e['participantLimit'];
  return limit == null ? '$n registered' : '$n / $limit registered';
}

/// Tags of a content item as strings.
List<String> contentTags(Map<String, dynamic> item) => ((item['tags'] as List?) ?? const []).map((e) => '$e').toList();

/// Short description for cards: the article summary, or the start of the body.
String contentSummary(Map<String, dynamic> item, {int max = 160}) {
  final s = '${item['summary'] ?? ''}'.trim();
  final text = s.isNotEmpty ? s : '${item['content'] ?? item['description'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim();
  return text.length <= max ? text : '${text.substring(0, max).trimRight()}…';
}

/// Publication date for announcements/articles, event date for events.
String contentDate(String type, Map<String, dynamic> item) =>
    type == 'events' ? eventWhen(item) : formatDate(parseDate(item['publicationDate'] ?? item['createdAt']));
