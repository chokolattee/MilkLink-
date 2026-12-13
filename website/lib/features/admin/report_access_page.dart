import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

/// Report Access Management (SuperAdmin only): which reports each Staff or
/// Admin account may open and which report actions it may use. The catalogue
/// (categories, reports, actions) comes from `/users/report-access/catalog`,
/// so this page never hardcodes the report list. The backend enforces every
/// assignment; the Reports module shows only what is assigned.
class ReportAccessPage extends StatefulWidget {
  const ReportAccessPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<ReportAccessPage> createState() => _ReportAccessPageState();
}

class _ReportAccessPageState extends State<ReportAccessPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/users/report-access', sortKey: 'fullName', ascending: true)..load();
  Map<String, dynamic>? _catalog;
  String? _catalogError;

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _api.get('/users/report-access/catalog').then((r) {
      if (mounted) setState(() => _catalog = mapOf(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _catalogError = errorText(e));
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Map<String, String> get _reportTitles => {
        for (final c in asMaps(_catalog?['categories']))
          for (final r in asMaps(c['reports'])) '${r['key']}': '${r['title']}',
      };

  Map<String, String> get _actionLabels => {for (final a in asMaps(_catalog?['actions'])) '${a['key']}': '${a['label']}'};

  List<String> _list(dynamic v) => ((v as List?) ?? const []).map((e) => '$e').toList();

  String _reportsText(RecordRow r) {
    final keys = _list(r['reports']);
    if (keys.isEmpty) return 'None';
    final total = _reportTitles.length;
    if (total > 0 && keys.length == total) return 'All reports ($total)';
    return '${keys.length} report${keys.length == 1 ? '' : 's'}: ${keys.map((k) => _reportTitles[k] ?? k).join(', ')}';
  }

  String _actionsText(RecordRow r) {
    final a = _list(r['actions']);
    return a.isEmpty ? 'None' : a.map((k) => _actionLabels[k] ?? k).join(', ');
  }

  Future<void> _edit(RecordRow r) async {
    final catalog = _catalog;
    if (catalog == null) return showSnack(context, _catalogError ?? 'The report list is still loading.');
    final result = await showDialog<Map<String, List<String>>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReportAccessEditor(account: r, catalog: catalog),
    );
    if (result == null) return;
    try {
      await _api.put('/users/${r['_id']}/report-access', body: result);
      if (mounted) showSnack(context, 'Report access updated.');
      await _q.load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Report Access',
      subtitle: 'Choose the reports each Staff and Admin account can open, and what they can do with them.',
      children: [
        if (_catalogError != null) ErrorBanner(_catalogError!),
        const InfoBanner('An account also needs the Reports module (Edit permissions) to open Reports. '
            'Accounts not yet assigned here keep their earlier access: reports matching their module permissions.'),
        FilterToolbar(query: _q, searchHint: 'Name or username', filters: const [
          FilterOption('role', 'Role', ['Staff', 'Admin']),
        ]),
        PortalTable(
          query: _q,
          columns: [
            TableCol.field('Account name', 'fullName', sortKey: 'fullName', flex: 2),
            TableCol.field('Username', 'username', sortKey: 'username'),
            TableCol.field('Role', 'role', sortKey: 'role'),
            TableCol('Assigned reports', (r) {
              final note = r['hasReportsModule'] == true ? null : 'No Reports module';
              return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(_reportsText(r), maxLines: 2, overflow: TextOverflow.ellipsis),
                if (r['assigned'] != true)
                  Text('Not assigned yet', style: Theme.of(context).textTheme.bodySmall)
                else if (note != null)
                  Text(note, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: MilkLinkColors.error)),
              ]);
            }, flex: 3, text: _reportsText),
            TableCol('Allowed actions', (r) => Text(_actionsText(r), maxLines: 2, overflow: TextOverflow.ellipsis), flex: 3, text: _actionsText),
            TableCol('Last updated', (r) => Text(r['updatedAt'] == null ? '—' : when(r['updatedAt'])), text: (r) => when(r['updatedAt'])),
          ],
          rowActions: [
            RowAction('Edit report access', Icons.assignment_ind_outlined, _edit),
          ],
        ),
      ],
    );
  }
}

/// Edit Report Access for one account: reports grouped by category with
/// Select all / Clear all, the report actions, a summary, and a confirmation
/// before saving. Returns `{reports, actions}` or null when cancelled.
class _ReportAccessEditor extends StatefulWidget {
  const _ReportAccessEditor({required this.account, required this.catalog});
  final Map<String, dynamic> account;
  final Map<String, dynamic> catalog;

  @override
  State<_ReportAccessEditor> createState() => _ReportAccessEditorState();
}

class _ReportAccessEditorState extends State<_ReportAccessEditor> {
  late final List<Map<String, dynamic>> _categories = asMaps(widget.catalog['categories']);
  late final List<Map<String, dynamic>> _actionDefs = asMaps(widget.catalog['actions']);
  late final Set<String> _initialReports = _set(widget.account['reports']);
  late final Set<String> _initialActions = _set(widget.account['actions']);
  late final Set<String> _reports = {..._initialReports};
  late final Set<String> _actions = {..._initialActions};

  static Set<String> _set(dynamic v) => ((v as List?) ?? const []).map((e) => '$e').toSet();

  List<String> _keysOf(Map<String, dynamic> c) => asMaps(c['reports']).map((r) => '${r['key']}').toList();

  String _titleOf(String key) {
    for (final c in _categories) {
      for (final r in asMaps(c['reports'])) {
        if (r['key'] == key) return '${r['title']}';
      }
    }
    return key;
  }

  String _actionLabel(String key) => '${_actionDefs.where((a) => a['key'] == key).firstOrNull?['label'] ?? key}';

  bool get _dirty =>
      _reports.length != _initialReports.length ||
      !_reports.containsAll(_initialReports) ||
      _actions.length != _initialActions.length ||
      !_actions.containsAll(_initialActions);

  // Saved in catalogue order so the audit log reads consistently.
  Map<String, List<String>> get _result => {
        'reports': [for (final c in _categories) ..._keysOf(c).where(_reports.contains)],
        'actions': [for (final a in _actionDefs) if (_actions.contains(a['key'])) '${a['key']}'],
      };

  Future<void> _save() async {
    final after = _result;
    final addedR = after['reports']!.where((k) => !_initialReports.contains(k)).toList();
    final removedR = _initialReports.where((k) => !_reports.contains(k)).toList();
    final addedA = after['actions']!.where((k) => !_initialActions.contains(k)).toList();
    final removedA = _initialActions.where((k) => !_actions.contains(k)).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply report access changes?'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${widget.account['fullName']} will have ${after['reports']!.length} report(s) and '
                  '${after['actions']!.length} action(s). The change is recorded in the audit log.'),
              for (final (title, items, color, sign) in [
                ('Reports added', addedR.map(_titleOf), MilkLinkColors.success, '+'),
                ('Reports removed', removedR.map(_titleOf), MilkLinkColors.error, '−'),
                ('Actions added', addedA.map(_actionLabel), MilkLinkColors.success, '+'),
                ('Actions removed', removedA.map(_actionLabel), MilkLinkColors.error, '−'),
              ])
                if (items.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text('$title (${items.length})', style: TextStyle(fontWeight: FontWeight.w700, color: color)),
                  for (final i in items) Text('$sign $i'),
                ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apply changes')),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context, after);
  }

  Future<void> _cancel() async {
    if (_dirty) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('The report access changes have not been saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep editing')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
          ],
        ),
      );
      if (leave != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    final total = _categories.fold<int>(0, (n, c) => n + _keysOf(c).length);
    final heading = theme.textTheme.labelMedium?.copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w700, color: MilkLinkColors.heading);
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Edit report access: ${widget.account['fullName']}'),
        const SizedBox(height: 4),
        Text('${statusLabel('${widget.account['role']}')} · ${_reports.length} of $total reports · ${_actions.length} actions',
            style: theme.textTheme.bodyMedium),
      ]),
      content: SizedBox(
        width: size.width < 760 ? size.width : 720,
        height: size.height * 0.7,
        child: ListView(children: [
          Row(children: [
            Expanded(child: Text('REPORTS', style: heading)),
            TextButton(onPressed: () => setState(() => _reports.addAll(_categories.expand(_keysOf))), child: const Text('Select all')),
            TextButton(onPressed: () => setState(_reports.clear), child: const Text('Clear all')),
          ]),
          for (final c in _categories) _category(c, theme),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text('ALLOWED ACTIONS', style: heading)),
            TextButton(onPressed: () => setState(() => _actions.addAll(_actionDefs.map((a) => '${a['key']}'))), child: const Text('Select all')),
            TextButton(onPressed: () => setState(_actions.clear), child: const Text('Clear all')),
          ]),
          Text('Actions apply to every report selected above.', style: theme.textTheme.bodySmall),
          for (final a in _actionDefs)
            CheckboxListTile(
              dense: true,
              controlAffinity: ListTileControlAffinity.leading,
              value: _actions.contains(a['key']),
              onChanged: (v) => setState(() => v == true ? _actions.add('${a['key']}') : _actions.remove('${a['key']}')),
              title: Text('${a['label']}'),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: MilkLinkColors.paleBlue, borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Summary', style: theme.textTheme.titleSmall),
              const SizedBox(height: 4),
              Text(_reports.isEmpty ? 'No reports assigned.' : _result['reports']!.map(_titleOf).join(', ')),
              const SizedBox(height: 4),
              Text(_actions.isEmpty ? 'No actions.' : _result['actions']!.map(_actionLabel).join(', '), style: theme.textTheme.bodySmall),
              if (_reports.isNotEmpty && !_actions.contains('view'))
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text('Without "View reports" the account sees no reports.',
                      style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.error)),
                ),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: const Text('Cancel')),
        FilledButton(onPressed: _dirty ? _save : null, child: const Text('Save changes')),
      ],
    );
  }

  Widget _category(Map<String, dynamic> c, ThemeData theme) {
    final keys = _keysOf(c);
    final on = keys.where(_reports.contains).length;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: on > 0 ? MilkLinkColors.primary.withValues(alpha: 0.4) : MilkLinkColors.cardBorder),
        borderRadius: BorderRadius.circular(MilkLinkRadii.md),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CheckboxListTile(
          dense: true,
          tristate: true,
          controlAffinity: ListTileControlAffinity.leading,
          value: on == 0 ? false : (on == keys.length ? true : null),
          onChanged: (_) => setState(() => on == keys.length ? _reports.removeAll(keys) : _reports.addAll(keys)),
          title: Text('${c['title']}', style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('$on of ${keys.length} selected', style: theme.textTheme.bodySmall),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(40, 0, 12, 8),
          child: Column(children: [
            for (final r in asMaps(c['reports']))
              CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _reports.contains(r['key']),
                onChanged: (v) => setState(() => v == true ? _reports.add('${r['key']}') : _reports.remove('${r['key']}')),
                title: Text('${r['title']}'),
              ),
          ]),
        ),
      ]),
    );
  }
}
