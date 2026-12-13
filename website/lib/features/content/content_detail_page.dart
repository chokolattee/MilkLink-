import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/records.dart';
import 'reader_pages.dart' show toggleEventRegistration;

/// Full-page announcement, article or event, replacing the old "View details"
/// dialogs. Three entry points share one layout ([ContentDetailView]):
/// - [ContentDetailPage] `/app/news/:type/:id`: signed-in readers (donors,
///   recipients, staff), from the audience-filtered `/content` API.
/// - [ContentDetailPage] with `admin: true` `/app/content/:type/:id`: Content
///   Management, from `/content/admin` (drafts and archived items, status, audience).
/// - [PublicContentPage] `/news/:type/:id`: signed-out visitors (published, public items only).
/// Lists open these with milkLinkPush, so Back returns to the list with its
/// search, filters and page unchanged; after a refresh Back opens the list fresh.

const _typeNames = {'announcements': 'Announcements', 'articles': 'Articles', 'events': 'Events'};

String _backLabel(String type) => 'Back to ${_typeNames[type] ?? 'News and Events'}';

/// The list a reader returns to when the detail page was opened directly.
String contentListPath(AppUser? user, String type, {bool admin = false}) {
  if (admin) return Uri(path: Modules.content.path, queryParameters: {'type': type}).toString();
  if (user != null && !user.isStaffAccount && (user.isDonor || user.isRecipient)) return '/app/$type';
  return Uri(path: Modules.news.path, queryParameters: {'type': type}).toString();
}

/// "← Back to Events" link.
class ContentBackLink extends StatelessWidget {
  const ContentBackLink({super.key, required this.type, required this.fallback});
  final String type;
  final String fallback;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => milkLinkBack(context, fallback),
          icon: const Icon(Icons.arrow_back, size: 18),
          label: Text(_backLabel(type)),
        ),
      );
}

/// The detail layout: featured image, category and tags, title, dates, event
/// facts, full text and gallery. Only fields the record has are shown.
class ContentDetailView extends StatelessWidget {
  const ContentDetailView({super.key, required this.type, required this.item, this.actions = const [], this.admin = false});
  final String type;
  final Map<String, dynamic> item;

  /// Buttons under the event facts (Register, Log in to register...).
  final List<Widget> actions;

  /// Content Management view: also status and audience.
  final bool admin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final events = type == 'events';
    final cover = coverUrl(item);
    final gallery = contentImages(item).map((i) => i.url).toList();
    // Full-size viewer browses the cover first, then the gallery.
    final all = <String>{if (cover != null) cover, ...gallery}.toList();
    final body = '${item['content'] ?? item['description'] ?? ''}'.trim();
    final summary = '${item['summary'] ?? ''}'.trim();
    final author = item['author'] is Map ? '${(item['author'] as Map)['fullName'] ?? ''}'.trim() : '';
    final audience = ((item['targetAudience'] as List?) ?? const []).join(', ');
    final published = item['publicationDate'] ?? item['createdAt'];

    final facts = <(IconData, String, String)>[
      if (events) ...[
        if (item['date'] != null) (Icons.event, 'Date', formatDate(parseDate(item['date']))),
        if (eventTimes(item).isNotEmpty) (Icons.schedule, 'Time', eventTimes(item)),
        if ('${item['venue'] ?? ''}'.trim().isNotEmpty) (Icons.place_outlined, 'Venue', '${item['venue']}'),
        if (item['registrationDeadline'] != null) (Icons.timer_outlined, 'Register by', formatDate(parseDate(item['registrationDeadline']))),
        (Icons.groups_outlined, 'Participants', eventSlotsLeft(item) == null ? eventCapacity(item) : '${eventCapacity(item)} · ${eventSlotsLeft(item)} left'),
        if (item['registrationStatus'] != null) (Icons.how_to_reg_outlined, 'Registration', '${item['registrationStatus']}'),
      ],
      if (admin && audience.isNotEmpty) (Icons.people_outline, 'Audience', audience),
    ];

    return LayoutBuilder(builder: (context, c) {
      final wide = c.maxWidth >= 720;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (cover != null)
          ClipRRect(
            borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
            child: AspectRatio(
              aspectRatio: 16 / 9,
              child: Material(
                color: MilkLinkColors.paleBlue,
                child: InkWell(
                  onTap: () => showImagePreview(context, all),
                  child: Image.network(cover,
                      fit: BoxFit.cover,
                      semanticLabel: 'Featured image. Opens full size.',
                      errorBuilder: (_, __, ___) => const Center(child: Icon(Icons.broken_image_outlined, color: MilkLinkColors.primary))),
                ),
              ),
            ),
          ),
        const SizedBox(height: 20),
        Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          if (admin && item['status'] != null) StatusBadge('${item['status']}'),
          if (events) StatusBadge(eventStatus(item)),
          ContentTaxonomyChips(item),
        ]),
        const SizedBox(height: 10),
        SelectableText('${item['title'] ?? ''}',
            style: (wide ? theme.textTheme.headlineMedium : theme.textTheme.headlineSmall)
                ?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        if (!events && published != null)
          Text(['Published ${formatDate(parseDate(published))}', if (author.isNotEmpty) 'by $author'].join(' '),
              style: theme.textTheme.bodyMedium?.copyWith(color: MilkLinkColors.text)),
        if (facts.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(MilkLinkSpacing.md),
            decoration: BoxDecoration(color: MilkLinkColors.paleBlue, borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
            child: Wrap(spacing: 24, runSpacing: 12, children: [
              for (final (icon, label, value) in facts)
                ConstrainedBox(
                  constraints: BoxConstraints(minWidth: wide ? 200 : c.maxWidth - 40, maxWidth: wide ? 320 : c.maxWidth - 40),
                  child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Icon(icon, size: 20, color: MilkLinkColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(label, style: theme.textTheme.labelSmall),
                        Text(value, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
                      ]),
                    ),
                  ]),
                ),
            ]),
          ),
        ],
        if (actions.isNotEmpty) ...[
          const SizedBox(height: 16),
          Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
        const SizedBox(height: 24),
        if (summary.isNotEmpty) ...[
          Text(summary, style: theme.textTheme.titleMedium?.copyWith(fontStyle: FontStyle.italic, fontWeight: FontWeight.w400)),
          const SizedBox(height: 16),
        ],
        if (body.isNotEmpty) SelectableText(body, style: theme.textTheme.bodyLarge?.copyWith(height: 1.6)),
        if (gallery.isNotEmpty) ...[
          const SizedBox(height: 28),
          Text('Gallery', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          // Two to four tiles per row, never wider than the column.
          ContentGallery(item, tileWidth: ((c.maxWidth - 24) / (wide ? 4 : 2)).clamp(120, 260).toDouble()),
        ],
        const SizedBox(height: 24),
      ]);
    });
  }
}

/// Keeps the reading column a comfortable width on large screens.
class _ReadingColumn extends StatelessWidget {
  const _ReadingColumn({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 880), child: child),
      );
}

/// Signed-in detail page (portal frame). Loads the item by id, so direct links
/// and browser refresh work; the API decides what this account may read.
class ContentDetailPage extends StatefulWidget {
  const ContentDetailPage({super.key, required this.auth, required this.type, required this.id, this.admin = false});
  final AuthController auth;
  final String type;
  final String id;

  /// Content Management view (`/content/admin`): needs the Content Management module.
  final bool admin;

  @override
  State<ContentDetailPage> createState() => _ContentDetailPageState();
}

class _ContentDetailPageState extends State<ContentDetailPage> {
  Map<String, dynamic>? _item;
  String? _error;
  bool _busy = false;

  bool get _validType => contentDetailTypes.contains(widget.type);
  AppUser? get _user => widget.auth.user;
  // Event registration is for donors and recipients, never staff accounts or the management view.
  bool get _canRegister => !widget.admin && !(_user?.isStaffAccount ?? true);

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!_validType) return setState(() => _error = 'This page does not exist.');
    try {
      final path = widget.admin ? '/content/admin/${widget.type}/${widget.id}' : '/content/${widget.type}/${widget.id}';
      final r = await widget.auth.api.get(path);
      if (mounted) setState(() => _item = mapOf(r.data));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _toggle() async {
    final item = _item;
    if (item == null || _busy) return;
    setState(() => _busy = true);
    final updated = await toggleEventRegistration(context, widget.auth.api, item);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (updated != null) _item = updated;
    });
  }

  @override
  Widget build(BuildContext context) {
    final fallback = contentListPath(_user, widget.type, admin: widget.admin);
    final item = _item;
    final block = item != null && widget.type == 'events' ? eventRegistrationBlock(item) : null;
    return PortalPage(
      title: _typeNames[widget.type] ?? 'News and Events',
      children: [
        _ReadingColumn(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            ContentBackLink(type: widget.type, fallback: fallback),
            const SizedBox(height: 8),
            if (_error != null)
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ErrorBanner(_error!),
                const SizedBox(height: 12),
                const EmptyState('This item is not available. It may have been unpublished or removed.', icon: Icons.article_outlined),
              ])
            else if (item == null)
              const LinearProgressIndicator()
            else
              ContentDetailView(
                type: widget.type,
                item: item,
                admin: widget.admin,
                actions: [
                  if (widget.type == 'events' && _canRegister)
                    FilledButton.icon(
                      onPressed: _busy || (item['registered'] != true && block != null) ? null : _toggle,
                      icon: Icon(item['registered'] == true ? Icons.event_busy_outlined : Icons.how_to_reg_outlined),
                      label: Text(item['registered'] == true ? 'Cancel registration' : (block ?? 'Register')),
                    ),
                  if (widget.type == 'events' && _canRegister && item['registered'] == true) const StatusBadge('Registered'),
                ],
              ),
          ]),
        ),
      ],
    );
  }
}

/// Public website detail page for signed-out visitors. Signed-in users reach
/// the same item inside their portal through [contentDetailPath].
class PublicContentPage extends StatefulWidget {
  const PublicContentPage({super.key, required this.auth, required this.type, required this.id});
  final AuthController auth;
  final String type;
  final String id;

  @override
  State<PublicContentPage> createState() => _PublicContentPageState();
}

class _PublicContentPageState extends State<PublicContentPage> {
  Map<String, dynamic>? _item;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (!contentDetailTypes.contains(widget.type)) {
      _error = 'This page does not exist.';
      return;
    }
    widget.auth.api.get('/content/${widget.type}/${widget.id}').then((r) {
      if (mounted) setState(() => _item = mapOf(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    final item = _item;
    final upcomingEvent = item != null && widget.type == 'events' && eventStatus(item) != 'Past';
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: InkWell(
          onTap: () => milkLinkGo(context, '/'),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            MilkLinkAssets.logo(height: 30),
            const SizedBox(width: 10),
            const Text('MilkLink'),
          ]),
        ),
      ),
      // Same scroll layout and footer as the member pages: footer at the
      // bottom of short pages, after the content on long ones.
      body: MemberScrollPage(children: [
        Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: _ReadingColumn(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => milkLinkBack(context, '/'),
                icon: const Icon(Icons.arrow_back, size: 18),
                label: Text(_backLabel(widget.type)),
              ),
            ),
            const SizedBox(height: 8),
            if (_error != null)
              const EmptyState('This item is not available. It may be for members only, or it was unpublished.', icon: Icons.article_outlined)
            else if (item == null)
              const LinearProgressIndicator()
            else
              ContentDetailView(
                type: widget.type,
                item: item,
                actions: [
                  if (upcomingEvent)
                    FilledButton.icon(
                      // After signing in, the visitor lands on the same event inside the portal.
                      onPressed: () => milkLinkGo(
                        context,
                        Uri(path: '/', queryParameters: {'login': '1', 'from': contentDetailPath('events', widget.id)}).toString(),
                      ),
                      icon: const Icon(Icons.login),
                      label: const Text('Log in to register'),
                    ),
                ],
              ),
          ]),
        ),
        ),
      ]),
    );
  }
}
