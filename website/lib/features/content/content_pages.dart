import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

String _type(String? raw) => contentTypes.containsKey(raw) ? raw! : 'announcements';

/// Switches content type by changing the `type` query parameter, so each type
/// gets a fresh page and the browser history works.
Widget _typeSwitch(BuildContext context, String path, String type) => SegmentedButton<String>(
      segments: [for (final e in contentTypes.entries) ButtonSegment(value: e.key, label: Text(e.value))],
      selected: {type},
      onSelectionChanged: (s) => milkLinkGo(context, Uri(path: path, queryParameters: {'type': s.first}).toString()),
    );

// ============================================================ readers

/// Published announcements, articles and events for the signed-in user's audience.
class NewsPage extends StatefulWidget {
  NewsPage({super.key, required this.auth, String? type}) : type = _type(type);
  final AuthController auth;
  final String type;

  @override
  State<NewsPage> createState() => _NewsPageState();
}

class _NewsPageState extends State<NewsPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/content/${widget.type}', pageSize: 12)..load();

  // Categories and tags used by content this user may read (from the API, not hardcoded).
  List<String> _categories = const [];
  List<String> _tags = const [];

  @override
  void initState() {
    super.initState();
    widget.auth.api.get('/content/${widget.type}/facets').then((r) {
      final d = r.data is Map ? r.data as Map : const {};
      if (!mounted) return;
      setState(() {
        _categories = ((d['categories'] as List?) ?? const []).map((e) => '$e').toList();
        _tags = ((d['tags'] as List?) ?? const []).map((e) => '$e').toList();
      });
    }).catchError((Object _) {
      // Filters are optional; the list still works without them.
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  // Staff, Admin and SuperAdmin read here; they manage items in Content Management.
  bool get _manager => widget.auth.user?.hasModule('content') ?? false;

  /// Opens the full page on top of this list; Back returns with filters and page kept.
  void _open(Map<String, dynamic> item) => milkLinkPush(context, contentDetailPath(widget.type, item['_id']));

  @override
  Widget build(BuildContext context) {
    final events = widget.type == 'events';
    return PortalPage(
      title: 'News and Events',
      subtitle: 'Announcements, articles and events from the milk bank.',
      actions: [
        _typeSwitch(context, Modules.news.path, widget.type),
        if (_manager)
          FilledButton.icon(
            onPressed: () => milkLinkGo(context, Uri(path: Modules.content.path, queryParameters: {'type': widget.type}).toString()),
            icon: const Icon(Icons.edit_note),
            label: const Text('Manage'),
          ),
      ],
      children: [
        // Rebuilt with the query so a category or tag clicked on a card shows in its dropdown.
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) => FilterToolbar(
            query: _q,
            searchHint: 'Search titles and tags',
            filters: [
              if (_categories.isNotEmpty) FilterOption('category', 'Category', _categories, labels: {for (final c in _categories) c: c}),
              if (_tags.isNotEmpty) FilterOption('tag', 'Tag', _tags, labels: {for (final t in _tags) t: '#$t'}),
              if (events) const FilterOption('upcoming', 'Events', ['true', 'false'], labels: {'true': 'Upcoming', 'false': 'All, including past'}),
            ],
          ),
        ),
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            if (_q.error != null) return ErrorBanner(_q.error!);
            if (_q.loading && _q.rows.isEmpty) return const LinearProgressIndicator();
            if (_q.rows.isEmpty) return const EmptyState('Nothing here yet.', icon: Icons.campaign_outlined);
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_q.loading) const LinearProgressIndicator(minHeight: 2),
              KpiGrid(minCardWidth: 280, cards: [for (final item in _q.rows) _card(item)]),
              const SizedBox(height: 12),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                Text('Page ${_q.page} of ${_q.pages}'),
                IconButton(tooltip: 'Previous page', onPressed: _q.page > 1 ? () => _q.setPage(_q.page - 1) : null, icon: const Icon(Icons.chevron_left)),
                IconButton(tooltip: 'Next page', onPressed: _q.page < _q.pages ? () => _q.setPage(_q.page + 1) : null, icon: const Icon(Icons.chevron_right)),
              ]),
            ]);
          },
        ),
      ],
    );
  }

  Widget _card(Map<String, dynamic> item) {
    final theme = Theme.of(context);
    return ContentCard(
      type: widget.type,
      item: item,
      onOpen: () => _open(item),
      onCategory: (c) => _q.setFilter('category', c),
      onTag: (t) => _q.setFilter('tag', t),
      footer: widget.type == 'events'
          ? Row(children: [
              Flexible(child: Text(eventCapacity(item), style: theme.textTheme.bodySmall)),
              if (item['registered'] == true) ...[const SizedBox(width: 8), const StatusBadge('Registered')],
            ])
          : null,
    );
  }
}

// ============================================================ admin

/// Admin: create, edit, publish and archive content; cover images and event
/// attendance. Content is archived, never deleted.
class ContentManagementPage extends StatefulWidget {
  ContentManagementPage({super.key, required this.auth, String? type}) : type = _type(type);
  final AuthController auth;
  final String type;

  @override
  State<ContentManagementPage> createState() => _ContentManagementPageState();
}

class _ContentManagementPageState extends State<ContentManagementPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/content/admin/${widget.type}', sortKey: 'createdAt')..load();
  ApiClient get _api => widget.auth.api;
  String get _t => widget.type;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() f, String done) async {
    try {
      await f();
      if (mounted) showSnack(context, done);
      await _q.load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  bool get _isAdmin => widget.auth.user?.isAdmin ?? false;
  bool _may(String action) => widget.auth.user?.canDo('content', action) ?? false;

  /// Opens the editor, saves the item, then applies cover image changes.
  /// The cover is uploaded after the save because it needs the item's id.
  Future<void> _edit([RecordRow? item]) async {
    // List rows carry only the cover; the detail call adds the gallery images.
    if (item != null) {
      try {
        item = mapOf((await _api.get('/content/admin/$_t/${item['_id']}')).data);
      } catch (e) {
        if (mounted) showSnack(context, errorText(e));
        return;
      }
      if (!mounted) return;
    }
    final result = await showDialog<ContentEditorResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ContentEditorDialog(type: _t, api: _api, initial: item, isAdmin: _isAdmin, may: _may),
    );
    if (result == null) return;
    String? id = item?['_id']?.toString();
    try {
      final r = id == null ? await _api.post('/content/admin/$_t', body: result.body) : await _api.patch('/content/admin/$_t/$id', body: result.body);
      id ??= mapOf(r.data)['_id']?.toString();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
      return;
    }
    var message = switch (result.body['status']) {
      'Published' => 'Published.',
      'Archived' => 'Archived.',
      _ => 'Draft saved.',
    };
    try {
      if (id != null && result.newCover != null) {
        await _api.multipart('/content/admin/$_t/$id/cover', fields: const {}, files: [result.newCover!]);
      } else if (id != null && result.removeCover) {
        await _api.delete('/content/admin/$_t/$id/cover');
      }
    } catch (e) {
      message = 'Saved, but the cover image was not updated: ${errorText(e)}';
    }
    if (id != null && (result.newImages.isNotEmpty || result.removedImageIds.isNotEmpty)) {
      final failed = await _syncGallery(id, result);
      if (failed.isNotEmpty) message = 'Saved, but some gallery images were not updated:\n${failed.join('\n')}';
    }
    if (mounted) showSnack(context, message);
    await _q.load();
  }

  /// Removes the images the admin removed, then uploads new ones one per
  /// request so progress can be shown and one bad file does not block the rest.
  /// Returns a message per failed image.
  Future<List<String>> _syncGallery(String id, ContentEditorResult result) async {
    final failed = <String>[];
    final total = result.removedImageIds.length + result.newImages.length;
    final progress = ValueNotifier<int>(0);
    if (mounted) {
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => PopScope(
          canPop: false,
          child: AlertDialog(
            title: const Text('Updating gallery images'),
            content: SizedBox(
              width: 360,
              child: ValueListenableBuilder<int>(
                valueListenable: progress,
                builder: (_, done, __) => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  LinearProgressIndicator(value: total == 0 ? null : done / total),
                  const SizedBox(height: 8),
                  Text('$done of $total done'),
                ]),
              ),
            ),
          ),
        ),
      );
    }
    for (final fileId in result.removedImageIds) {
      try {
        await _api.delete('/content/admin/$_t/$id/images/$fileId');
      } catch (e) {
        failed.add('Could not remove an image: ${errorText(e)}');
      }
      progress.value++;
    }
    for (final f in result.newImages) {
      try {
        await _api.multipart('/content/admin/$_t/$id/images', fields: const {}, files: [f]);
      } catch (e) {
        failed.add('${f.filename}: ${errorText(e)}');
      }
      progress.value++;
    }
    if (mounted) Navigator.of(context, rootNavigator: true).pop();
    progress.dispose();
    return failed;
  }

  /// Full-page view (with status and audience); Back returns to this list unchanged.
  void _view(RecordRow item) => milkLinkPush(context, contentAdminDetailPath(_t, item['_id']));

  String _audience(RecordRow r) {
    final a = (r['targetAudience'] as List?) ?? const [];
    return a.isEmpty ? 'Not set' : a.join(', ');
  }

  Future<void> _participants(RecordRow item) async {
    try {
      final r = await _api.get('/content/admin/events/${item['_id']}');
      if (!mounted) return;
      await showDialog(context: context, builder: (_) => _ParticipantsDialog(api: _api, event: mapOf(r.data), canEdit: _may('edit')));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _publish(RecordRow r) async {
    final ok = await confirmDialog(context, title: 'Publish "${r['title']}"?', message: 'It becomes visible to: ${_audience(r)}.', confirm: 'Publish');
    if (ok) await _run(() => _api.post('/content/admin/$_t/${r['_id']}/publish'), 'Published.');
  }

  Future<void> _unpublish(RecordRow r) async {
    final ok = await confirmDialog(context,
        title: 'Unpublish "${r['title']}"?', message: 'It goes back to Draft and is hidden from readers.', confirm: 'Unpublish');
    if (ok) await _run(() => _api.patch('/content/admin/$_t/${r['_id']}', body: {'status': 'Draft'}), 'Moved to Draft.');
  }

  Future<void> _archive(RecordRow r) async {
    final ok = await confirmDialog(context,
        title: 'Archive "${r['title']}"?', message: 'Archived items are hidden from readers but kept for administrators.', confirm: 'Archive');
    if (ok) await _run(() => _api.post('/content/admin/$_t/${r['_id']}/archive'), 'Archived.');
  }

  Future<void> _restore(RecordRow r) async {
    final ok = await confirmDialog(context,
        title: 'Restore "${r['title']}"?', message: 'It returns to Draft. Publish it again to show it to readers.', confirm: 'Restore');
    if (ok) await _run(() => _api.patch('/content/admin/$_t/${r['_id']}', body: {'status': 'Draft'}), 'Restored to Draft.');
  }

  /// Permanent delete: the item and all its uploaded images. Cannot be undone.
  Future<void> _delete(RecordRow r) async {
    final ok = await confirmDialog(
      context,
      title: 'Delete "${r['title']}" permanently?',
      message: 'The item, its cover and all its gallery images are deleted for good. This cannot be undone. '
          'To only hide it from readers, use Archive instead.',
      confirm: 'Delete permanently',
    );
    if (ok) await _run(() => _api.delete('/content/admin/$_t/${r['_id']}'), 'Deleted.');
  }

  /// Featured image: the cover, else the first gallery image.
  String? _featured(RecordRow r) => coverUrl(r) ?? contentImages(r).map((i) => i.url).firstOrNull;

  Widget _card(RecordRow r) {
    final theme = Theme.of(context);
    final url = _featured(r);
    final published = r['status'] == 'Published';
    final images = contentImages(r).length + (coverUrl(r) != null ? 1 : 0);
    final placeholder = ColoredBox(
      color: MilkLinkColors.paleBlue,
      child: Center(
        child: Icon(switch (_t) { 'events' => Icons.event_outlined, 'articles' => Icons.menu_book_outlined, _ => Icons.campaign_outlined },
            size: 40, color: MilkLinkColors.primary),
      ),
    );
    final image = AspectRatio(
      aspectRatio: 16 / 9,
      child: url == null ? placeholder : Image.network(url, fit: BoxFit.cover, semanticLabel: 'Featured image', errorBuilder: (_, __, ___) => placeholder),
    );
    final details = Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        StatusBadge('${r['status']}'),
        Text(contentDate(_t, r), style: theme.textTheme.bodySmall),
        if (images > 1) Text('· $images images', style: theme.textTheme.bodySmall),
      ]),
      const SizedBox(height: 8),
      Text('${r['title']}', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600), maxLines: 2, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 6),
      Text(contentSummary(r, max: 220), maxLines: 3, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodyMedium),
      const SizedBox(height: 6),
      Text('Audience: ${_audience(r)}', style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (_may('edit')) OutlinedButton.icon(onPressed: () => _edit(r), icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Edit')),
        if (published && _may('unpublish'))
          OutlinedButton.icon(onPressed: () => _unpublish(r), icon: const Icon(Icons.unpublished_outlined, size: 18), label: const Text('Unpublish'))
        else if (!published && _may('publish'))
          FilledButton.tonalIcon(onPressed: () => _publish(r), icon: const Icon(Icons.publish, size: 18), label: const Text('Publish')),
        if (_may('delete'))
          TextButton.icon(
          onPressed: () => _delete(r),
          style: TextButton.styleFrom(foregroundColor: MilkLinkColors.error),
          icon: const Icon(Icons.delete_outline, size: 18),
          label: const Text('Delete'),
        ),
        PopupMenuButton<String>(
          tooltip: 'More actions',
          onSelected: (v) => switch (v) {
            'view' => _view(r),
            'participants' => _participants(r),
            'restore' => _restore(r),
            _ => _archive(r),
          },
          itemBuilder: (_) => [
            const PopupMenuItem(value: 'view', child: Text('View full page')),
            if (_t == 'events') const PopupMenuItem(value: 'participants', child: Text('Participants')),
            if (r['status'] != 'Archived' && _may('archive')) const PopupMenuItem(value: 'archive', child: Text('Archive')),
            if (r['status'] == 'Archived' && _may('restore')) const PopupMenuItem(value: 'restore', child: Text('Restore to draft')),
          ],
        ),
      ]),
    ]);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _view(r),
        child: LayoutBuilder(builder: (context, c) {
          // Wide: image beside the text. Narrow: image on top.
          if (c.maxWidth < 640) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              image,
              Padding(padding: const EdgeInsets.all(MilkLinkSpacing.md), child: details),
            ]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: c.maxWidth >= 900 ? 300 : 240, child: image),
            Expanded(child: Padding(padding: const EdgeInsets.all(MilkLinkSpacing.md), child: details)),
          ]);
        }),
      ),
    );
  }

  Widget _cards() {
    return ListenableBuilder(
      listenable: _q,
      builder: (context, _) {
        final theme = Theme.of(context);
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_q.loading) const LinearProgressIndicator(minHeight: 2),
          if (_q.error != null) ErrorBanner(_q.error!),
          if (!_q.loading && _q.error == null && _q.rows.isEmpty)
            Card(
              margin: EdgeInsets.zero,
              child: Padding(
                padding: const EdgeInsets.all(MilkLinkSpacing.xl),
                child: Column(children: [
                  const EmptyState('No content here yet.', icon: Icons.post_add_outlined),
                  const SizedBox(height: 8),
                  if (_may('create')) FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Create the first one')),
                ]),
              ),
            ),
          for (final r in _q.rows) ...[_card(r), const SizedBox(height: MilkLinkSpacing.md)],
          if (_q.total > 0)
            Wrap(alignment: WrapAlignment.center, crossAxisAlignment: WrapCrossAlignment.center, spacing: 12, runSpacing: 8, children: [
              OutlinedButton.icon(
                onPressed: _q.page > 1 && !_q.loading ? () => _q.setPage(_q.page - 1) : null,
                icon: const Icon(Icons.chevron_left),
                label: const Text('Previous'),
              ),
              Text('Page ${_q.page} of ${_q.pages} · ${_q.total} item(s)', style: theme.textTheme.bodyMedium),
              OutlinedButton.icon(
                onPressed: _q.page < _q.pages && !_q.loading ? () => _q.setPage(_q.page + 1) : null,
                icon: const Icon(Icons.chevron_right),
                label: const Text('Next'),
              ),
            ]),
        ]);
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Content Management',
      subtitle: 'Drafts are visible only to content managers. Published items reach only the audiences you choose.',
      actions: [
        _typeSwitch(context, Modules.content.path, _t),
        if (_may('create')) FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('New')),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: 'Search titles, categories and tags', filters: [
          const FilterOption('status', 'Status', ['Draft', 'Published', 'Archived']),
          FilterOption('audience', 'Audience', [for (final a in contentAudiences) if (a != 'Admin' || _isAdmin) a], labels: {for (final a in contentAudiences) a: a}),
        ]),
        // Cards, not a table: each item shows one featured image, title,
        // excerpt, date and its actions. The full gallery opens in View.
        _cards(),
      ],
    );
  }
}

class _ParticipantsDialog extends StatefulWidget {
  const _ParticipantsDialog({required this.api, required this.event, required this.canEdit});
  final ApiClient api;
  final Map<String, dynamic> event;

  /// The account holds content:edit, which marking attendance requires.
  final bool canEdit;

  @override
  State<_ParticipantsDialog> createState() => _ParticipantsDialogState();
}

class _ParticipantsDialogState extends State<_ParticipantsDialog> {
  late Map<String, dynamic> _event = widget.event;

  Future<void> _mark(String userId, String attendance) async {
    try {
      final r = await widget.api.patch('/content/admin/events/${_event['_id']}/attendance', body: {'userId': userId, 'attendance': attendance});
      if (mounted) setState(() => _event = mapOf(r.data));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final people = asMaps(_event['participants']).where((p) => p['status'] == 'Registered').toList();
    final attended = people.where((p) => p['attendance'] == 'Attended').length;
    return AlertDialog(
      title: Text('Participants · ${_event['title']}'),
      content: SizedBox(
        width: 720,
        height: 480,
        child: people.isEmpty
            ? const EmptyState('No one has registered yet.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                StatLine([('Registered', '${people.length}'), ('Attended', '$attended')]),
                const SizedBox(height: 12),
                Expanded(
                  child: ListView(children: [
                    for (final p in people)
                      () {
                        final u = mapOf(p['user']);
                        return ListTile(
                          title: Text('${u['fullName'] ?? '—'}'),
                          subtitle: Text('${statusLabel('${u['role'] ?? ''}')} · ${u['contactNumber'] ?? ''}'),
                          // Marking attendance needs content:edit (the API checks too); others see the status only.
                          trailing: !widget.canEdit
                              ? StatusBadge(p['attendance'] == 'Pending' ? 'Not marked' : '${p['attendance']}')
                              : SegmentedButton<String>(
                            segments: const [
                              ButtonSegment(value: 'Attended', label: Text('Attended')),
                              ButtonSegment(value: 'Absent', label: Text('Absent')),
                            ],
                            emptySelectionAllowed: true,
                            selected: {if (p['attendance'] != 'Pending') '${p['attendance']}'},
                            onSelectionChanged: (s) => _mark('${u['_id']}', s.isEmpty ? 'Pending' : s.first),
                          ),
                        );
                      }(),
                  ]),
                ),
              ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}
