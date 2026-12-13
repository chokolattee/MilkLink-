import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/records.dart';

/// Donor and recipient reader pages: one page per content type (Events,
/// Announcements, Articles) plus My Events. Every list comes from the
/// audience-filtered `/content` API; only staff with content.manage publish.

const _titles = {
  'announcements': ('Announcements', 'Official notices from the Pasig City Human Milk Bank.'),
  'articles': ('Articles', 'Breastfeeding, milk donation, infant feeding and maternal health.'),
  'events': ('Events', 'Activities you can join. Register while registration is open and slots remain.'),
};

/// Registers or cancels, then shows the confirmation. Returns the updated event, or null on failure.
Future<Map<String, dynamic>?> toggleEventRegistration(BuildContext context, ApiClient api, Map<String, dynamic> e) async {
  final registered = e['registered'] == true;
  if (registered) {
    final ok = await confirmDialog(context,
        title: 'Cancel registration?', message: 'You can register again while registration is open and slots remain.', confirm: 'Cancel registration');
    if (!ok) return null;
  }
  try {
    final r = await api.post('/content/events/${e['_id']}/${registered ? 'unregister' : 'register'}');
    final updated = mapOf(r.data);
    if (!context.mounted) return updated;
    if (registered) {
      showSnack(context, 'Registration cancelled.');
    } else {
      await showDialog(
        context: context,
        builder: (ctx) => AlertDialog(
          icon: const Icon(Icons.check_circle, color: MilkLinkColors.success, size: 40),
          title: const Text('Registration confirmed'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${e['title']}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(eventWhen(e)),
            const SizedBox(height: 10),
            const Text('A confirmation was added to your notifications. You will also be notified if the date, time or venue changes.'),
          ]),
          actions: [FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Done'))],
        ),
      );
    }
    return updated;
  } catch (err) {
    if (context.mounted) showSnack(context, errorText(err));
    return null;
  }
}

/// Registration state of an event: a badge plus the reason it is closed.
Widget eventRegistrationLine(BuildContext context, Map<String, dynamic> e) {
  final theme = Theme.of(context);
  final left = eventSlotsLeft(e);
  final block = eventRegistrationBlock(e);
  return Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
    Text(left == null ? eventCapacity(e) : '${eventCapacity(e)} · $left slot${left == 1 ? '' : 's'} left', style: theme.textTheme.bodySmall),
    if (e['registrationDeadline'] != null) Text('Register by ${formatDate(parseDate(e['registrationDeadline']))}', style: theme.textTheme.bodySmall),
    if (e['registered'] == true)
      const StatusBadge('Registered')
    else if (block != null)
      Text(block, style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.error)),
  ]);
}

class ContentReaderPage extends StatefulWidget {
  const ContentReaderPage({super.key, required this.auth, required this.type, this.openId});
  final AuthController auth;

  /// announcements, articles or events.
  final String type;

  /// Item to open on arrival (from a notification or dashboard link).
  final String? openId;

  @override
  State<ContentReaderPage> createState() => _ContentReaderPageState();
}

class _ContentReaderPageState extends State<ContentReaderPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/content/${widget.type}', pageSize: 12)..load();
  late final ContentReads _reads = ContentReads(widget.auth.api);
  List<String> _categories = const [];

  ApiClient get _api => widget.auth.api;
  bool get _events => widget.type == 'events';
  String get _entity => switch (widget.type) { 'announcements' => 'Announcement', 'articles' => 'Article', _ => 'Event' };

  @override
  void initState() {
    super.initState();
    _reads.load(_entity).then((_) {
      if (mounted) setState(() {});
    });
    _api.get('/content/${widget.type}/facets').then((r) {
      if (!mounted) return;
      setState(() => _categories = ((mapOf(r.data)['categories'] as List?) ?? const []).map((e) => '$e').toList());
    }).catchError((Object _) {});
    if (widget.openId != null) WidgetsBinding.instance.addPostFrameCallback((_) => _openById(widget.openId!));
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _openById(String id) async {
    try {
      final r = await _api.get('/content/${widget.type}/$id');
      if (mounted) await _open(mapOf(r.data));
    } catch (e) {
      if (mounted) showSnack(context, 'That item is no longer available.');
    }
  }

  Future<void> _open(Map<String, dynamic> item) async {
    _reads.markSeen(item['_id']).then((_) {
      if (mounted) setState(() {});
    });
    final block = _events ? eventRegistrationBlock(item) : null;
    await showContentDialog(context, widget.type, item, actions: [
      if (_events)
        FilledButton(
          onPressed: item['registered'] != true && block != null
              ? null
              : () async {
                  Navigator.pop(context);
                  final updated = await toggleEventRegistration(context, _api, item);
                  if (updated != null) await _q.load();
                },
          child: Text(item['registered'] == true ? 'Cancel registration' : (block ?? 'Register')),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    return _events ? _eventsPage(context) : _readingRoom(context);
  }

  Future<void> _toggle(Map<String, dynamic> e) async {
    final updated = await toggleEventRegistration(context, _api, e);
    if (updated != null) await _q.load();
  }

  /// Events: search, upcoming/all and topic chips, then event cards with a
  /// calendar tile, slots bar and an inline Register / Cancel button.
  Widget _eventsPage(BuildContext context) {
    final (title, subtitle) = _titles[widget.type]!;
    final theme = Theme.of(context);
    return PortalPage(
      title: title,
      subtitle: subtitle,
      actions: [
        FilledButton.icon(onPressed: () => milkLinkGo(context, Modules.myEvents.path), icon: const Icon(Icons.event_available_outlined), label: const Text('My Events')),
      ],
      children: [
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            final upcoming = _q.filters['upcoming'] != 'false';
            final category = _q.filters['category'];
            return Wrap(spacing: 8, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 300,
                child: TextField(
                  decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search events', isDense: true),
                  onChanged: _q.setSearch,
                ),
              ),
              ChoiceChip(label: const Text('Upcoming'), selected: upcoming, onSelected: (_) => _q.setFilter('upcoming', 'true')),
              ChoiceChip(label: const Text('All, including past'), selected: !upcoming, onSelected: (_) => _q.setFilter('upcoming', 'false')),
              if (_categories.isNotEmpty) ...[
                const SizedBox(width: 8),
                ChoiceChip(label: const Text('All topics'), selected: category == null, onSelected: (_) => _q.setFilter('category', null)),
                for (final c in _categories) ChoiceChip(label: Text(c), selected: category == c, onSelected: (_) => _q.setFilter('category', c)),
              ],
              IconButton(tooltip: 'Refresh', onPressed: _q.load, icon: const Icon(Icons.refresh)),
            ]);
          },
        ),
        const SizedBox(height: MilkLinkSpacing.lg),
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            if (_q.error != null) return ErrorBanner(_q.error!);
            if (_q.loading && _q.rows.isEmpty) return const LinearProgressIndicator();
            if (_q.rows.isEmpty) return const MemberCard(child: EmptyState('No events right now. Check back soon.', icon: Icons.event_busy_outlined));
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_q.loading) const LinearProgressIndicator(minHeight: 2),
              MemberGrid(minWidth: 360, maxColumns: 2, children: [
                for (final e in _q.rows) _EventCard(e: e, onOpen: () => _open(e), onToggle: () => _toggle(e), onCategory: (c) => _q.setFilter('category', c)),
              ]),
              if (_q.pages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(tooltip: 'Previous page', onPressed: _q.page > 1 ? () => _q.setPage(_q.page - 1) : null, icon: const Icon(Icons.chevron_left)),
                    Text('Page ${_q.page} of ${_q.pages}', style: theme.textTheme.bodyMedium),
                    IconButton(tooltip: 'Next page', onPressed: _q.page < _q.pages ? () => _q.setPage(_q.page + 1) : null, icon: const Icon(Icons.chevron_right)),
                  ]),
                ),
            ]);
          },
        ),
      ],
    );
  }


  /// Announcements and Articles: search, category chips, a featured latest item and a card grid.
  Widget _readingRoom(BuildContext context) {
    final (title, subtitle) = _titles[widget.type]!;
    final theme = Theme.of(context);
    final articles = widget.type == 'articles';
    return PortalPage(
      title: title,
      subtitle: subtitle,
      children: [
        if (_reads.count > 0) ...[
          InfoBanner('You have ${_reads.count} unread ${title.toLowerCase()}. They are marked "Unread" below.', icon: Icons.mark_email_unread_outlined),
          const SizedBox(height: 12),
        ],
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            final category = _q.filters['category'];
            return Wrap(spacing: 8, runSpacing: 10, crossAxisAlignment: WrapCrossAlignment.center, children: [
              SizedBox(
                width: 300,
                child: TextField(
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search), hintText: 'Search ${title.toLowerCase()}', isDense: true),
                  onChanged: _q.setSearch,
                ),
              ),
              if (_categories.isNotEmpty) ...[
                ChoiceChip(label: const Text('All topics'), selected: category == null, onSelected: (_) => _q.setFilter('category', null)),
                for (final c in _categories) ChoiceChip(label: Text(c), selected: category == c, onSelected: (_) => _q.setFilter('category', c)),
              ],
              IconButton(tooltip: 'Refresh', onPressed: _q.load, icon: const Icon(Icons.refresh)),
            ]);
          },
        ),
        const SizedBox(height: MilkLinkSpacing.lg),
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            if (_q.error != null) return ErrorBanner(_q.error!);
            if (_q.loading && _q.rows.isEmpty) return const LinearProgressIndicator();
            if (_q.rows.isEmpty) {
              return MemberCard(child: EmptyState('No ${title.toLowerCase()} right now.', icon: articles ? Icons.menu_book_outlined : Icons.campaign_outlined));
            }
            // The newest item leads the first page, unfiltered.
            final featured = _q.page == 1 && _q.filters.isEmpty && _q.search.trim().isEmpty ? _q.rows.first : null;
            final rest = featured == null ? _q.rows : _q.rows.skip(1).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_q.loading) const LinearProgressIndicator(minHeight: 2),
              if (featured != null) ...[
                Text(articles ? 'Featured article' : 'Latest announcement',
                    style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                const SizedBox(height: 12),
                _FeaturedContent(
                  type: widget.type,
                  item: featured,
                  unread: _reads.isUnread(featured['_id']),
                  onOpen: () => _open(featured),
                  onCategory: (c) => _q.setFilter('category', c),
                ),
                if (rest.isNotEmpty) ...[
                  const SizedBox(height: MilkLinkSpacing.xl),
                  Text(articles ? 'More to read' : 'Earlier announcements',
                      style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                ],
              ],
              MemberGrid(minWidth: 300, maxColumns: 3, children: [for (final item in rest) _card(item)]),
              if (_q.pages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(tooltip: 'Previous page', onPressed: _q.page > 1 ? () => _q.setPage(_q.page - 1) : null, icon: const Icon(Icons.chevron_left)),
                    Text('Page ${_q.page} of ${_q.pages}'),
                    IconButton(tooltip: 'Next page', onPressed: _q.page < _q.pages ? () => _q.setPage(_q.page + 1) : null, icon: const Icon(Icons.chevron_right)),
                  ]),
                ),
            ]);
          },
        ),
      ],
    );
  }

  Widget _card(Map<String, dynamic> item) {
    final unread = _reads.isUnread(item['_id']);
    final fresh = isNewContent(item);
    return ContentCard(
      type: widget.type,
      item: item,
      onOpen: () => _open(item),
      onCategory: (c) => _q.setFilter('category', c),
      footer: _events
          ? eventRegistrationLine(context, item)
          : Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (unread) const StatusBadge('Unread'),
              if (fresh && !unread) const StatusBadge('New'),
              if (widget.type == 'articles') Text(_readingTime(item), style: Theme.of(context).textTheme.bodySmall),
            ]),
    );
  }
}

/// Calendar tile with an event's month and day. [strong] fills it in blue.
class EventDateTile extends StatelessWidget {
  const EventDateTile(this.date, {super.key, this.strong = true});
  final DateTime? date;
  final bool strong;

  static const _months = ['JAN', 'FEB', 'MAR', 'APR', 'MAY', 'JUN', 'JUL', 'AUG', 'SEP', 'OCT', 'NOV', 'DEC'];

  @override
  Widget build(BuildContext context) {
    final fg = strong ? Colors.white : MilkLinkColors.heading;
    return Container(
      width: 64,
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(color: strong ? MilkLinkColors.primary : MilkLinkColors.paleBlue, borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
      child: Column(children: [
        Text(date == null ? '' : _months[date!.month - 1], style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600)),
        Text(date == null ? '—' : '${date!.day}', style: TextStyle(color: fg, fontSize: 24, fontWeight: FontWeight.w800)),
      ]),
    );
  }
}

/// One event on the Events page: date tile, details, slots bar and the registration button.
class _EventCard extends StatelessWidget {
  const _EventCard({required this.e, required this.onOpen, required this.onToggle, this.onCategory});
  final Map<String, dynamic> e;
  final VoidCallback onOpen;
  final VoidCallback onToggle;
  final ValueChanged<String>? onCategory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final registered = e['registered'] == true;
    final past = eventPast(e);
    final block = eventRegistrationBlock(e);
    final limit = e['participantLimit'];
    final count = (e['registeredCount'] as num?) ?? 0;
    final left = eventSlotsLeft(e);
    final times = eventTimes(e);
    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 16, color: MilkLinkColors.text),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: theme.textTheme.bodySmall)),
          ]),
        );
    return MemberCard(
      onTap: onOpen,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          EventDateTile(parseDate(e['date']), strong: !past),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              ContentTaxonomyChips(e, onCategory: onCategory, maxTags: 2),
              const SizedBox(height: 6),
              Text('${e['title']}',
                  style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700),
                  maxLines: 2, overflow: TextOverflow.ellipsis),
              if (times.isNotEmpty) line(Icons.schedule, times),
              if ('${e['venue'] ?? ''}'.isNotEmpty) line(Icons.place_outlined, '${e['venue']}'),
              if (e['registrationDeadline'] != null) line(Icons.event_note_outlined, 'Register by ${formatDate(parseDate(e['registrationDeadline']))}'),
            ]),
          ),
        ]),
        const SizedBox(height: 14),
        if (limit is num && limit > 0) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: (count / limit).clamp(0, 1).toDouble(),
              minHeight: 6,
              backgroundColor: MilkLinkColors.paleBlue,
              color: left == 0 ? MilkLinkColors.warning : MilkLinkColors.primary,
            ),
          ),
          const SizedBox(height: 4),
        ],
        Text(left == null ? eventCapacity(e) : '${eventCapacity(e)} · $left slot${left == 1 ? '' : 's'} left', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (registered) ...[
            const StatusBadge('Registered'),
            if (!past)
              TextButton(style: TextButton.styleFrom(foregroundColor: MilkLinkColors.error), onPressed: onToggle, child: const Text('Cancel registration')),
          ] else if (block == null)
            FilledButton.icon(onPressed: onToggle, icon: const Icon(Icons.how_to_reg_outlined, size: 18), label: const Text('Register'))
          else
            Text(block, style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.error)),
          TextButton(onPressed: onOpen, child: const Text('View details')),
        ]),
      ]),
    );
  }
}

/// Small headline figure for the My Events summary.
class _MiniFigure extends StatelessWidget {
  const _MiniFigure({required this.icon, required this.value, required this.label});
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      padding: const EdgeInsets.all(MilkLinkSpacing.md),
      child: Row(children: [
        CircleAvatar(radius: 22, backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12), child: Icon(icon, color: MilkLinkColors.primary)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
            Text(label, style: theme.textTheme.bodySmall),
          ]),
        ),
      ]),
    );
  }
}

/// The soonest registered event, highlighted with a countdown.
class _NextEventCard extends StatelessWidget {
  const _NextEventCard({required this.e, required this.onOpen, required this.onCancel});
  final Map<String, dynamic> e;
  final VoidCallback onOpen;
  final VoidCallback onCancel;

  /// "Today", "Tomorrow" or "In N days", counted in calendar days.
  static String countdown(DateTime? d) {
    if (d == null) return '';
    final now = DateTime.now();
    final days = DateTime(d.year, d.month, d.day).difference(DateTime(now.year, now.month, now.day)).inDays;
    return switch (days) { <= 0 => 'Today', 1 => 'Tomorrow', _ => 'In $days days' };
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final date = parseDate(e['date']);
    final times = eventTimes(e);
    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(icon, size: 18, color: MilkLinkColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
          ]),
        );
    return MemberCard(
      onTap: onOpen,
      color: MilkLinkColors.paleBlue.withValues(alpha: 0.45),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        EventDateTile(date),
        const SizedBox(width: 20),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: MilkLinkColors.primary, borderRadius: BorderRadius.circular(12)),
              child: Text(countdown(date), style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
            const SizedBox(height: 10),
            Text('${e['title']}', style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
            line(Icons.event_outlined, formatDate(date)),
            if (times.isNotEmpty) line(Icons.schedule, times),
            if ('${e['venue'] ?? ''}'.isNotEmpty) line(Icons.place_outlined, '${e['venue']}'),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              const StatusBadge('Registered'),
              FilledButton(onPressed: onOpen, child: const Text('View details')),
              TextButton(style: TextButton.styleFrom(foregroundColor: MilkLinkColors.error), onPressed: onCancel, child: const Text('Cancel registration')),
            ]),
          ]),
        ),
      ]),
    );
  }
}

/// Approximate reading time from the article body (about 200 words a minute).
String _readingTime(Map<String, dynamic> item) {
  final words = '${item['content'] ?? ''}'.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).length;
  final minutes = (words / 200).ceil().clamp(1, 999);
  return '$minutes min read';
}

/// The lead announcement or article: a wide card with the cover beside the text.
class _FeaturedContent extends StatelessWidget {
  const _FeaturedContent({required this.type, required this.item, required this.unread, required this.onOpen, required this.onCategory});
  final String type;
  final Map<String, dynamic> item;
  final bool unread;
  final VoidCallback onOpen;
  final ValueChanged<String> onCategory;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cover = coverUrl(item);
    final summary = contentSummary(item);
    final art = MemberArtwork(icon: type == 'articles' ? Icons.menu_book_outlined : Icons.campaign_outlined, height: 280);
    final picture = cover == null
        ? art
        : Image.network(cover, height: 280, fit: BoxFit.cover, semanticLabel: 'Cover image', errorBuilder: (_, __, ___) => art);
    final text = Padding(
      padding: const EdgeInsets.all(MilkLinkSpacing.lg),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Wrap(spacing: 6, runSpacing: 6, children: [
          if (unread) const StatusBadge('Unread') else if (isNewContent(item)) const StatusBadge('New'),
          ContentTaxonomyChips(item, onCategory: onCategory, maxTags: 3),
        ]),
        const SizedBox(height: 10),
        Text('${item['title']}',
            style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700),
            maxLines: 3, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 6),
        Text([contentDate(type, item), if (type == 'articles') _readingTime(item)].join(' · '), style: theme.textTheme.bodySmall),
        if (summary.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(summary, style: theme.textTheme.bodyLarge, maxLines: 4, overflow: TextOverflow.ellipsis),
        ],
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: onOpen,
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: Text(type == 'articles' ? 'Read article' : 'Read announcement'),
        ),
      ]),
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.xl), side: const BorderSide(color: MilkLinkColors.cardBorder)),
      child: InkWell(
        onTap: onOpen,
        child: LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 760
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 5, child: picture),
                  Expanded(flex: 6, child: text),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [picture, text]),
        ),
      ),
    );
  }
}

/// Events the user registered for, split into upcoming and past.
class MyEventsPage extends StatelessWidget {
  const MyEventsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => asMaps((await auth.api.get('/content/events/mine')).data),
      builder: (context, raw, reload) {
        // Everything here is the user's own registration.
        final events = [for (final e in raw) {...e, 'registered': true}];
        int byDate(Map<String, dynamic> a, Map<String, dynamic> b) =>
            (parseDate(a['date']) ?? DateTime(0)).compareTo(parseDate(b['date']) ?? DateTime(0));
        final upcoming = events.where((e) => !eventPast(e)).toList()..sort(byDate);
        final past = events.where(eventPast).toList()..sort((a, b) => byDate(b, a));
        final next = upcoming.firstOrNull;
        final later = upcoming.skip(1).toList();
        final theme = Theme.of(context);
        final heading = theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700);

        Future<void> cancel(Map<String, dynamic> e) async {
          final updated = await toggleEventRegistration(context, auth.api, e);
          if (updated != null) await reload();
        }

        Widget card(Map<String, dynamic> e) =>
            _EventCard(e: e, onOpen: () => showContentDialog(context, 'events', e), onToggle: () => cancel(e));

        return PortalPage(
          title: 'My Events',
          subtitle: 'Events you registered for. You are notified of any schedule change.',
          actions: [
            IconButton(tooltip: 'Refresh', onPressed: reload, icon: const Icon(Icons.refresh)),
            FilledButton.icon(onPressed: () => milkLinkGo(context, Modules.events.path), icon: const Icon(Icons.event), label: const Text('Browse events')),
          ],
          children: [
            MemberGrid(minWidth: 200, maxColumns: 3, gap: 16, children: [
              _MiniFigure(icon: Icons.how_to_reg_outlined, value: '${events.length}', label: 'Registrations'),
              _MiniFigure(icon: Icons.upcoming_outlined, value: '${upcoming.length}', label: 'Upcoming'),
              _MiniFigure(icon: Icons.history, value: '${past.length}', label: 'Past'),
            ]),
            const SizedBox(height: MilkLinkSpacing.xl),
            Text('Your next event', style: heading),
            const SizedBox(height: MilkLinkSpacing.md),
            if (next == null)
              MemberCard(
                child: Column(children: [
                  const EmptyState('You are not registered for any upcoming event.', icon: Icons.event_busy_outlined),
                  FilledButton.icon(onPressed: () => milkLinkGo(context, Modules.events.path), icon: const Icon(Icons.event), label: const Text('Find an event')),
                ]),
              )
            else
              _NextEventCard(e: next, onOpen: () => showContentDialog(context, 'events', next), onCancel: () => cancel(next)),
            if (later.isNotEmpty) ...[
              const SizedBox(height: MilkLinkSpacing.xl),
              Text('Also coming up (${later.length})', style: heading),
              const SizedBox(height: MilkLinkSpacing.md),
              MemberGrid(minWidth: 360, maxColumns: 2, children: [for (final e in later) card(e)]),
            ],
            const SizedBox(height: MilkLinkSpacing.xl),
            Text('Past events (${past.length})', style: heading),
            const SizedBox(height: MilkLinkSpacing.md),
            if (past.isEmpty)
              const MemberCard(child: EmptyState('No past events yet.', icon: Icons.history))
            else
              MemberGrid(minWidth: 360, maxColumns: 2, children: [for (final e in past) card(e)]),
          ],
        );
      },
    );
  }
}
