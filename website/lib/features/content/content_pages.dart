import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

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
        FilterToolbar(
          query: _q,
          searchHint: 'Search titles',
          filters: [
            if (events) const FilterOption('upcoming', 'Events', ['true', 'false'], labels: {'true': 'Upcoming', 'false': 'All, including past'}),
          ],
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
    final cover = coverUrl(item);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _open(item),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (cover != null)
            Image.network(cover, height: 150, fit: BoxFit.cover, errorBuilder: (_, __, ___) => const SizedBox.shrink()),
          Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${item['title']}', style: theme.textTheme.titleMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              const SizedBox(height: 4),
              if (widget.type == 'events') ...[
                Text(eventWhen(item), style: theme.textTheme.bodySmall),
                Row(children: [
                  Text(eventCapacity(item), style: theme.textTheme.bodySmall),
                  if (item['registered'] == true) ...[const SizedBox(width: 8), const StatusBadge('Registered')],
                ]),
              ] else
                Text(day(item['publicationDate'] ?? item['createdAt']), style: theme.textTheme.bodySmall),
            ]),
          ),
        ]),
      ),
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

  Future<void> _edit([RecordRow? item]) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => ContentEditorDialog(type: _t, initial: item));
    if (body == null) return;
    await _run(() => item == null ? _api.post('/content/admin/$_t', body: body) : _api.patch('/content/admin/$_t/${item['_id']}', body: body), 'Saved.');
  }

  Future<void> _cover(RecordRow item) async {
    final file = await pickImage(context);
    if (file == null) return;
    await _run(() => _api.multipart('/content/admin/$_t/${item['_id']}/cover', fields: const {}, files: [file]), 'Cover image updated.');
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
          if (r['status'] != 'Published') await _api.patch('/content/admin/$_t/${r['_id']}', body: {'status': 'Published'});
        }
      } catch (_) {
        failed++;
      }
    }
    if (mounted) showSnack(context, failed == 0 ? 'Done.' : '$failed item(s) could not be updated.');
  }

  String _detail(RecordRow r) => _t == 'events'
      ? eventWhen(r)
      : _t == 'announcements'
          ? 'For: ${(r['targetAudience'] as List?)?.join(', ') ?? '—'}'
          : '${r['category'] ?? 'Uncategorized'}';

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Content Management',
      subtitle: 'Only published items are shown to readers. Announcements reach the audiences you choose.',
      actions: [
        _typeSwitch(context, Modules.content.path, _t),
        FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('New')),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: 'Search titles', filters: const [
          FilterOption('status', 'Status', ['Draft', 'Published', 'Archived']),
        ]),
        PortalTable(
          query: _q,
          emptyMessage: 'Nothing yet.',
          onRowTap: _edit,
          columns: [
            TableCol.field('Title', 'title', sortKey: 'title', flex: 3),
            TableCol(_t == 'events' ? 'When and where' : (_t == 'announcements' ? 'Audience' : 'Category'),
                (r) => Text(_detail(r), overflow: TextOverflow.ellipsis), flex: 2, sortKey: _t == 'events' ? 'date' : null, text: _detail),
            if (_t != 'events')
              TableCol('Published', (r) => Text(day(r['publicationDate'])), sortKey: 'publicationDate', text: (r) => day(r['publicationDate'])),
            TableCol('Created', (r) => Text(day(r['createdAt'])), sortKey: 'createdAt', text: (r) => day(r['createdAt'])),
            TableCol.status('Status', 'status', sortKey: 'status'),
          ],
          rowActions: [
            RowAction('Edit', Icons.edit_outlined, _edit),
            RowAction('Set cover image', Icons.image_outlined, _cover),
            RowAction('Publish', Icons.publish, (r) => _run(() => _api.patch('/content/admin/$_t/${r['_id']}', body: {'status': 'Published'}), 'Published.'),
                visible: (r) => r['status'] != 'Published'),
            RowAction('Participants', Icons.groups_outlined, _participants, visible: (_) => _t == 'events'),
            RowAction('Archive', Icons.archive_outlined, (r) => _run(() => _api.post('/content/admin/$_t/${r['_id']}/archive'), 'Archived.'),
                visible: (r) => r['status'] != 'Archived', destructive: true),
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
