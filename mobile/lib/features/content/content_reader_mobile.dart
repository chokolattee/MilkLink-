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

/// Opens an item's full-screen page over the current list (`/app/news/:type/:id`).
/// Back returns to the list with its search and filters kept; [onReturn]
/// then refreshes it (registration may have changed). Pass the item map so the
/// route uses its opaque `ref`, not the database id.
Future<void> openContentDetail(BuildContext context, String type, Object item, {Future<void> Function()? onReturn}) async {
  await milkLinkPush(context, contentDetailPath(type, item));
  if (onReturn != null) await onReturn();
}

/// Full-screen announcement, article or event. Loads the item by id from the
/// audience-filtered `/content` API, so links from notifications work too.
/// Shows only the fields the record has; Register is for donors and recipients.
class ContentDetailMobile extends StatelessWidget {
  const ContentDetailMobile({super.key, required this.auth, required this.type, required this.id});
  final AuthController auth;
  final String type;
  final String id;

  @override
  Widget build(BuildContext context) {
    if (!contentDetailTypes.contains(type)) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('This page does not exist.')));
    }
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/content/$type/$id')).data),
      builder: (context, item, reload) {
        final theme = Theme.of(context);
        final events = type == 'events';
        final cover = coverUrl(item);
        final gallery = contentImages(item).map((i) => i.url).toList();
        final all = <String>{if (cover != null) cover, ...gallery}.toList();
        final block = events ? eventRegistrationBlock(item) : null;
        final left = events ? eventSlotsLeft(item) : null;
        final author = item['author'] is Map ? '${(item['author'] as Map)['fullName'] ?? ''}'.trim() : '';
        final summary = '${item['summary'] ?? ''}'.trim();
        final body = '${item['content'] ?? item['description'] ?? ''}'.trim();
        final tags = contentTags(item);
        final canRegister = events && !(auth.user?.isStaffAccount ?? true);
        final width = MediaQuery.sizeOf(context).width;
        // Two gallery columns on phones, three on tablets.
        final columns = width >= 600 ? 3 : 2;

        return [
          if (cover != null)
            AspectRatio(
              aspectRatio: 16 / 9,
              child: Material(
                color: MilkLinkColors.paleBlue,
                child: InkWell(
                  onTap: () => openImageViewerMobile(context, all),
                  child: Image.network(cover,
                      fit: BoxFit.cover,
                      semanticLabel: 'Featured image. Opens full size.',
                      errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, color: MilkLinkColors.primary))),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if ('${item['category'] ?? ''}'.isNotEmpty || tags.isNotEmpty)
                Wrap(spacing: 6, runSpacing: 6, children: [
                  if ('${item['category'] ?? ''}'.isNotEmpty)
                    Chip(
                      label: Text('${item['category']}'),
                      visualDensity: VisualDensity.compact,
                      labelStyle: const TextStyle(color: MilkLinkColors.primary, fontWeight: FontWeight.w600),
                      backgroundColor: MilkLinkColors.paleBlue,
                      side: BorderSide.none,
                    ),
                  for (final t in tags) Chip(label: Text('#$t'), visualDensity: VisualDensity.compact, side: BorderSide.none),
                ]),
              const SizedBox(height: 8),
              SelectableText('${item['title'] ?? ''}',
                  style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              if (!events && (item['publicationDate'] ?? item['createdAt']) != null)
                Text(['Published ${day(item['publicationDate'] ?? item['createdAt'])}', if (author.isNotEmpty) 'by $author'].join(' '),
                    style: theme.textTheme.bodySmall),
            ]),
          ),
          if (events)
            FactList([
              ('Date', item['date'] == null ? null : day(item['date'])),
              ('Time', eventTimes(item).isEmpty ? null : eventTimes(item)),
              ('Venue', '${item['venue'] ?? ''}'.trim().isEmpty ? null : '${item['venue']}'),
              ('Register by', item['registrationDeadline'] == null ? null : day(item['registrationDeadline'])),
              ('Participants', left == null ? eventCapacity(item) : '$left left · ${eventCapacity(item)}'),
              if (canRegister) ('Your registration', item['registered'] == true ? 'You are registered' : (block ?? 'Open')),
            ]),
          if (canRegister)
            Inset(FilledButton(
              style: wideButton,
              onPressed: item['registered'] != true && block != null
                  ? null
                  : () async {
                      if (await toggleEventRegistrationMobile(context, auth.api, item)) await reload();
                    },
              child: Text(item['registered'] == true ? 'Cancel registration' : (block ?? 'Register')),
            )),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (summary.isNotEmpty) ...[
                Text(summary, style: theme.textTheme.titleMedium?.copyWith(fontStyle: FontStyle.italic, fontWeight: FontWeight.w400)),
                const SizedBox(height: 12),
              ],
              if (body.isNotEmpty) SelectableText(body, style: theme.textTheme.bodyLarge?.copyWith(height: 1.6)),
            ]),
          ),
          if (gallery.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: Text('Gallery', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: GridView.count(
                crossAxisCount: columns,
                mainAxisSpacing: 8,
                crossAxisSpacing: 8,
                childAspectRatio: 4 / 3,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                children: [
                  for (var i = 0; i < gallery.length; i++)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Material(
                        color: MilkLinkColors.paleBlue,
                        child: InkWell(
                          onTap: () => openImageViewerMobile(context, all, index: all.indexOf(gallery[i])),
                          child: Image.network(gallery[i],
                              fit: BoxFit.cover,
                              semanticLabel: 'Image ${i + 1}',
                              errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined))),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 32),
        ];
      },
    );
  }
}

/// Full-screen image viewer: swipe between images, pinch to zoom.
Future<void> openImageViewerMobile(BuildContext context, List<String> urls, {int index = 0}) {
  if (urls.isEmpty) return Future.value();
  return Navigator.of(context, rootNavigator: true).push(MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => _ImageViewerMobile(urls: urls, start: index < 0 ? 0 : index),
  ));
}

class _ImageViewerMobile extends StatefulWidget {
  const _ImageViewerMobile({required this.urls, required this.start});
  final List<String> urls;
  final int start;

  @override
  State<_ImageViewerMobile> createState() => _ImageViewerMobileState();
}

class _ImageViewerMobileState extends State<_ImageViewerMobile> {
  late final PageController _page = PageController(initialPage: widget.start);
  late int _i = widget.start;

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(widget.urls.length > 1 ? '${_i + 1} / ${widget.urls.length}' : ''),
      ),
      body: PageView.builder(
        controller: _page,
        itemCount: widget.urls.length,
        onPageChanged: (i) => setState(() => _i = i),
        itemBuilder: (_, i) => InteractiveViewer(
          maxScale: 4,
          child: Center(
            child: Image.network(widget.urls[i],
                fit: BoxFit.contain,
                semanticLabel: 'Image ${i + 1} of ${widget.urls.length}',
                errorBuilder: (_, __, ___) => const Text('Image unavailable', style: TextStyle(color: Colors.white))),
          ),
        ),
      ),
    );
  }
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

  // Links from notifications (`?id=…`) open the item's page over the list.
  Future<void> _openById(String id) => _open({'_id': id});

  Future<void> _open(Map<String, dynamic> item) async {
    _reads.markSeen(item['_id']).then((_) {
      if (mounted) setState(() {});
    });
    await openContentDetail(context, widget.type, item, onReturn: _q.refresh);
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
              onTap: () => openContentDetail(context, 'events', e, onReturn: reload),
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
