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

  Future<void> _toggleRegistration(Map<String, dynamic> e) async {
    final registered = e['registered'] == true;
    try {
      await widget.auth.api.post('/content/events/${e['_id']}/${registered ? 'unregister' : 'register'}');
      if (mounted) showSnack(context, registered ? 'Registration cancelled.' : 'You are registered.');
      await _q.load();
    } catch (err) {
      if (mounted) showSnack(context, errorText(err));
    }
  }

  void _open(Map<String, dynamic> item) {
    showContentDialog(context, widget.type, item, actions: [
      if (widget.type == 'events')
        FilledButton(
          onPressed: () {
            Navigator.pop(context);
            _toggleRegistration(item);
          },
          child: Text(item['registered'] == true ? 'Cancel registration' : 'Register'),
        ),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final events = widget.type == 'events';
    return PortalPage(
      title: 'News and Events',
      subtitle: 'Announcements, articles and events from the milk bank.',
      actions: [_typeSwitch(context, Modules.news.path, widget.type)],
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
              Text(eventCapacity(item), style: theme.textTheme.bodySmall),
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
      builder: (_) => ContentEditorDialog(type: _t, api: _api, initial: item, isAdmin: _isAdmin),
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

  Future<void> _view(RecordRow item) async {
    try {
      final r = await _api.get('/content/admin/$_t/${item['_id']}');
      if (mounted) await showContentDialog(context, _t, mapOf(r.data), showAudience: true);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  String _audience(RecordRow r) {
    final a = (r['targetAudience'] as List?) ?? const [];
    return a.isEmpty ? 'Not set' : a.join(', ');
  }

  Future<void> _participants(RecordRow item) async {
    try {
      final r = await _api.get('/content/admin/events/${item['_id']}');
      if (!mounted) return;
      await showDialog(context: context, builder: (_) => _ParticipantsDialog(api: _api, event: mapOf(r.data)));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _bulk(List<RecordRow> rows, String action) async {
    final archive = action == 'archive';
    final ok = await confirmDialog(context,
        title: archive ? 'Archive ${rows.length} item(s)?' : 'Publish ${rows.length} item(s)?',
        message: archive ? 'Archived items are hidden from readers. They are kept, not deleted.' : 'Published items become visible to their audience.',
        confirm: archive ? 'Archive' : 'Publish');
    if (!ok) return;
    var failed = 0;
    for (final r in rows) {
      try {
        if (archive) {
          if (r['status'] != 'Archived') await _api.post('/content/admin/$_t/${r['_id']}/archive');
        } else {
          if (r['status'] != 'Published') await _api.post('/content/admin/$_t/${r['_id']}/publish');
        }
      } catch (_) {
        failed++;
      }
    }
    if (mounted) showSnack(context, failed == 0 ? 'Done.' : '$failed item(s) could not be updated.');
    await _q.load();
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Content Management',
      subtitle: 'Drafts are visible only to content managers. Published items reach only the audiences you choose.',
      actions: [
        _typeSwitch(context, Modules.content.path, _t),
        FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('New')),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: 'Search titles, categories and tags', filters: [
          const FilterOption('status', 'Status', ['Draft', 'Published', 'Archived']),
          FilterOption('audience', 'Audience', [for (final a in contentAudiences) if (a != 'Admin' || _isAdmin) a], labels: {for (final a in contentAudiences) a: a}),
        ]),
        PortalTable(
          query: _q,
          emptyMessage: 'Nothing yet. Use New to create one.',
          onRowTap: _edit,
          columns: [
            TableCol.field('Title', 'title', sortKey: 'title', flex: 3),
            TableCol('Category', (r) => Text('${r['category'] ?? '—'}', overflow: TextOverflow.ellipsis), flex: 2, sortKey: 'category', text: (r) => '${r['category'] ?? ''}'),
            TableCol('Tags', (r) {
              final tags = contentTags(r);
              return tags.isEmpty ? const Text('—') : Text(tags.map((t) => '#$t').join(' '), overflow: TextOverflow.ellipsis, maxLines: 2);
            }, flex: 2, text: (r) => contentTags(r).join(', ')),
            TableCol('Audience', (r) => Text(_audience(r), overflow: TextOverflow.ellipsis), flex: 2, text: _audience),
            TableCol.status('Status', 'status', sortKey: 'status'),
            TableCol('Last Updated', (r) => Text(day(r['updatedAt'] ?? r['createdAt'])), sortKey: 'updatedAt', text: (r) => day(r['updatedAt'] ?? r['createdAt'])),
          ],
          rowActions: [
            RowAction('View', Icons.visibility_outlined, _view),
            RowAction('Edit', Icons.edit_outlined, _edit),
            RowAction('Publish', Icons.publish, (r) async {
              final ok = await confirmDialog(context,
                  title: 'Publish "${r['title']}"?', message: 'It becomes visible to: ${_audience(r)}.', confirm: 'Publish');
              if (ok) await _run(() => _api.post('/content/admin/$_t/${r['_id']}/publish'), 'Published.');
            }, visible: (r) => r['status'] != 'Published'),
            RowAction('Participants', Icons.groups_outlined, _participants, visible: (_) => _t == 'events'),
            RowAction('Archive', Icons.archive_outlined, (r) async {
              final ok = await confirmDialog(context,
                  title: 'Archive "${r['title']}"?', message: 'Archived items are hidden from readers but kept for administrators.', confirm: 'Archive');
              if (ok) await _run(() => _api.post('/content/admin/$_t/${r['_id']}/archive'), 'Archived.');
            }, visible: (r) => r['status'] != 'Archived', destructive: true),
          ],
          bulkActions: [
            BulkAction('Publish', Icons.publish, (rows) => _bulk(rows, 'publish')),
            BulkAction('Archive', Icons.archive_outlined, (rows) => _bulk(rows, 'archive')),
          ],
        ),
      ],
    );
  }
}

class _ParticipantsDialog extends StatefulWidget {
  const _ParticipantsDialog({required this.api, required this.event});
  final ApiClient api;
  final Map<String, dynamic> event;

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
                          trailing: SegmentedButton<String>(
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
