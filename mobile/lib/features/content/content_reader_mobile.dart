import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';

/// Phone readers for donors and recipients: Events, Announcements, Articles
/// and My Events. Lists come from the audience-filtered `/content` API.

const _empty = {'announcements': 'No announcements right now.', 'articles': 'No articles yet.', 'events': 'No upcoming events.'};

/// Registers or cancels, with a confirmation sheet. Returns true when it changed.
Future<bool> toggleEventRegistrationMobile(BuildContext context, ApiClient api, Map<String, dynamic> e) async {
  final registered = e['registered'] == true;
  if (registered) {
    final ok = await showConfirmSheet(context,
        title: 'Cancel registration?', message: 'You can register again while registration is open and slots remain.', confirm: 'Cancel registration', destructive: true);
    if (!ok || !context.mounted) return false;
  }
  try {
    await api.post('/content/events/${e['_id']}/${registered ? 'unregister' : 'register'}');
    if (!context.mounted) return true;
    if (registered) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Registration cancelled.')));
    } else {
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const Icon(Icons.check_circle, color: MilkLinkColors.success, size: 48),
              const SizedBox(height: 8),
              Text('Registration confirmed', textAlign: TextAlign.center, style: Theme.of(ctx).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text('${e['title']}', textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.w600)),
              Text(eventWhen(e), textAlign: TextAlign.center),
              const SizedBox(height: 8),
              const Text('A confirmation is in your notifications. You will be told if the date, time or venue changes.', textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(style: wideButton, onPressed: () => Navigator.pop(ctx), child: const Text('Done')),
            ]),
          ),
        ),
      );
    }
    return true;
  } catch (err) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(err))));
    return false;
  }
}

/// Full item in a bottom sheet, with Register for events.
Future<void> showContentSheet(BuildContext context, ApiClient api, String type, Map<String, dynamic> item, {Future<void> Function()? onChanged}) {
  final events = type == 'events';
  final block = events ? eventRegistrationBlock(item) : null;
  final left = events ? eventSlotsLeft(item) : null;
  final author = item['author'] is Map ? '${(item['author'] as Map)['fullName'] ?? ''}' : '';
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      maxChildSize: 0.95,
      builder: (_, controller) => ListView(controller: controller, padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        ContentCover(coverUrl(item), height: 200),
        const SizedBox(height: 12),
        if (item['category'] != null) Text('${item['category']}'.toUpperCase(), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: MilkLinkColors.primary)),
        Text('${item['title']}', style: Theme.of(ctx).textTheme.titleLarge),
        const SizedBox(height: 6),
        if (events) ...[
          FactList([
            ('When', eventWhen(item)),
            ('Registration deadline', item['registrationDeadline'] == null ? null : when(item['registrationDeadline'])),
            ('Slots', left == null ? eventCapacity(item) : '$left left · ${eventCapacity(item)}'),
            ('Registration', item['registered'] == true ? 'You are registered' : (block ?? 'Open')),
          ]),
        ] else
          Text(['Published ${day(item['publicationDate'] ?? item['createdAt'])}', if (author.isNotEmpty) 'by $author'].join(' '),
              style: Theme.of(ctx).textTheme.bodySmall),
        const SizedBox(height: 12),
        if ('${item['summary'] ?? ''}'.isNotEmpty) ...[
          Text('${item['summary']}', style: const TextStyle(fontStyle: FontStyle.italic)),
          const SizedBox(height: 12),
        ],
        SelectableText('${item['content'] ?? item['description'] ?? ''}', style: const TextStyle(height: 1.5)),
        if (events) ...[
          const SizedBox(height: 20),
          FilledButton(
            style: wideButton,
            onPressed: item['registered'] != true && block != null
                ? null
                : () async {
                    Navigator.pop(ctx);
                    final changed = await toggleEventRegistrationMobile(context, api, item);
                    if (changed && onChanged != null) await onChanged();
                  },
            child: Text(item['registered'] == true ? 'Cancel registration' : (block ?? 'Register')),
          ),
        ],
      ]),
    ),
  );
}

/// One content type as a touch list.
class ContentListMobile extends StatefulWidget {
  const ContentListMobile({super.key, required this.auth, required this.type, this.openId});
  final AuthController auth;

  /// announcements, articles or events.
  final String type;
  final String? openId;

  @override
  State<ContentListMobile> createState() => _ContentListMobileState();
}

class _ContentListMobileState extends State<ContentListMobile> {
  late final MobileListQuery _q = MobileListQuery.get(widget.auth.api, '/content/${widget.type}');
  late final ContentReads _reads = ContentReads(widget.auth.api);

  bool get _events => widget.type == 'events';
  String get _entity => switch (widget.type) { 'announcements' => 'Announcement', 'articles' => 'Article', _ => 'Event' };

  @override
  void initState() {
    super.initState();
    _reads.load(_entity).then((_) {
      if (mounted) setState(() {});
    });
    if (widget.openId != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openById(widget.openId!));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _openById(String id) async {
    try {
      final r = await widget.auth.api.get('/content/${widget.type}/$id');
      if (mounted) await _open(mapOf(r.data));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('That item is no longer available.')));
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    _reads.markSeen(item['_id']).then((_) {
      if (mounted) setState(() {});
    });
    await showContentSheet(context, widget.auth.api, widget.type, item, onChanged: _q.refresh);
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Search',
      emptyMessage: _empty[widget.type]!,
      emptyIcon: _events ? Icons.event_busy_outlined : Icons.campaign_outlined,
      header: [
        if (_events)
          Inset(OutlinedButton.icon(
            style: wideOutlined,
            onPressed: () => milkLinkGo(context, Modules.myEvents.path),
            icon: const Icon(Icons.event_available_outlined),
            label: const Text('My Events'),
          )),
        if (!_events && _reads.count > 0) Inset(InfoBanner('${_reads.count} unread. Unread items are marked below.', icon: Icons.mark_email_unread_outlined)),
      ],
      filters: [
        if (_events) const MobileFilter('upcoming', 'Show', ['false'], labels: {'false': 'Include past events'}),
      ],
      itemBuilder: (context, item) {
        final unread = _reads.isUnread(item['_id']);
        final left = eventSlotsLeft(item);
        final block = _events ? eventRegistrationBlock(item) : null;
        return RecordCard(
          title: '${item['title']}',
          subtitle: _events ? null : contentSummary(item, max: 90),
          status: _events
              ? (item['registered'] == true ? 'Registered' : (block == null ? 'Open' : 'Closed'))
              : (unread ? 'Unread' : (isNewContent(item) ? 'New' : null)),
          leading: ContentThumb(url: coverUrl(item), icon: _events ? Icons.event_outlined : Icons.campaign_outlined),
          lines: _events
              ? [
                  (Icons.event, eventWhen(item)),
                  (Icons.groups_outlined, left == null ? eventCapacity(item) : '$left slot${left == 1 ? '' : 's'} left'),
                  if (item['registrationDeadline'] != null) (Icons.timer_outlined, 'Register by ${day(item['registrationDeadline'])}'),
                ]
              : [(Icons.calendar_today_outlined, [day(item['publicationDate'] ?? item['createdAt']), if (item['category'] != null) '${item['category']}'].join(' · '))],
          onTap: () => _open(item),
        );
      },
    );
  }
}

/// Small rounded cover image for list cards, or an icon when there is none.
class ContentThumb extends StatelessWidget {
  const ContentThumb({super.key, required this.url, required this.icon});
  final String? url;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final fallback = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(color: MilkLinkColors.paleBlue, borderRadius: BorderRadius.circular(8)),
      child: Icon(icon, color: MilkLinkColors.primary),
    );
    if (url == null) return fallback;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: Image.network(url!, width: 48, height: 48, fit: BoxFit.cover, errorBuilder: (_, __, ___) => fallback),
    );
  }
}

/// Events the user registered for, upcoming first, then past.
class MyEventsMobile extends StatelessWidget {
  const MyEventsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return MobileAsync<List<Map<String, dynamic>>>(
      load: () async => asMaps((await auth.api.get('/content/events/mine')).data),
      builder: (context, events, reload) {
        final upcoming = events.where((e) => !eventPast(e)).toList();
        final past = events.where(eventPast).toList().reversed.toList();
        Widget card(Map<String, dynamic> e, {required bool isPast}) => RecordCard(
              title: '${e['title']}',
              status: isPast ? 'Past' : 'Registered',
              leading: ContentThumb(url: coverUrl(e), icon: Icons.event_outlined),
              lines: [(Icons.event, eventWhen(e)), (Icons.groups_outlined, eventCapacity(e))],
              onTap: () => showContentSheet(context, auth.api, 'events', e, onChanged: reload),
            );
        return [
          FigureGrid(tiles: [
            FigureTile(label: 'Upcoming', value: '${upcoming.length}', icon: Icons.upcoming_outlined),
            FigureTile(label: 'Attended or past', value: '${past.length}', icon: Icons.history),
          ]),
          Inset(Text('Upcoming', style: Theme.of(context).textTheme.titleMedium)),
          if (upcoming.isEmpty) const Inset(Text('You are not registered for any upcoming event.')),
          for (final e in upcoming) card(e, isPast: false),
          Inset(Text('Past', style: Theme.of(context).textTheme.titleMedium)),
          if (past.isEmpty) const Inset(Text('No past events yet.')),
          for (final e in past) card(e, isPast: true),
          Inset(OutlinedButton.icon(
            style: wideOutlined,
            onPressed: () => milkLinkGo(context, Modules.events.path),
            icon: const Icon(Icons.event),
            label: const Text('Browse events'),
          )),
        ];
      },
    );
  }
}
