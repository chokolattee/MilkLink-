import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/report_access_matrix.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

/// Super Admin assignment page. Backend catalogue and authorization are the
/// source of truth; Reports only lists reports assigned to the signed-in user.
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
    final keys = _list(r['actions']);
    return keys.isEmpty ? 'None' : keys.map((key) => _actionLabels[key] ?? key).join(', ');
  }

  Future<void> _edit(RecordRow r) async {
    final catalog = _catalog;
    if (catalog == null) return showSnack(context, _catalogError ?? 'The report list is still loading.');
    final result = await showDialog<Map<String, Set<String>>>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _ReportAccessEditor(account: r, catalog: catalog),
    );
    if (result == null) return;
    try {
      await _api.put('/users/${r['_id']}/report-access', body: {
        'assignments': reportAssignmentsToJson(asMaps(catalog['categories']), asMaps(catalog['actions']), result),
      });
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
      subtitle: 'Choose each report and action available to Staff and Admin accounts.',
      children: [
        if (_catalogError != null) ErrorBanner(_catalogError!),
        const InfoBanner('Reports module access is also required. Unassigned accounts keep their existing module-based access until a Super Admin assigns report access.'),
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

class _ReportAccessEditor extends StatefulWidget {
  const _ReportAccessEditor({required this.account, required this.catalog});
  final Map<String, dynamic> account;
  final Map<String, dynamic> catalog;

  @override
  State<_ReportAccessEditor> createState() => _ReportAccessEditorState();
}

class _ReportAccessEditorState extends State<_ReportAccessEditor> {
  late final List<Map<String, dynamic>> _categories = asMaps(widget.catalog['categories']);
  late final List<Map<String, dynamic>> _actions = asMaps(widget.catalog['actions']);
  late final Map<String, Set<String>> _initial = reportAssignmentsFromJson({
    'assignments': widget.account['assignments'],
    'reports': widget.account['reports'],
    'actions': widget.account['actions'],
  });
  late Map<String, Set<String>> _assignments = _copy(_initial);

  Map<String, Set<String>> _copy(Map<String, Set<String>> source) => {for (final entry in source.entries) entry.key: {...entry.value}};

  bool get _dirty {
    if (_assignments.length != _initial.length) return true;
    for (final entry in _assignments.entries) {
      final before = _initial[entry.key] ?? const <String>{};
      if (entry.value.length != before.length || !entry.value.containsAll(before)) return true;
    }
    return false;
  }

  Future<void> _save() async {
    final after = reportAssignmentsToJson(_categories, _actions, _assignments);
    final actionCount = after.fold<int>(0, (total, entry) => total + (entry['actions'] as List).length);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply report access changes?'),
        content: Text('${widget.account['fullName']} will have ${after.length} report(s) and $actionCount action(s). The change is recorded in the audit log.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apply changes')),
        ],
      ),
    );
    if (ok == true && mounted) Navigator.pop(context, _assignments);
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
    final size = MediaQuery.sizeOf(context);
    final enabled = widget.account['hasReportsModule'] == true;
    return AlertDialog(
      title: Text('Edit report access: ${widget.account['fullName']}'),
      content: SizedBox(
        width: size.width < 760 ? size.width : 720,
        height: size.height * 0.7,
        child: SingleChildScrollView(
          child: ReportAccessMatrix(
            categories: _categories,
            actions: _actions,
            assignments: _assignments,
            enabled: enabled,
            onChanged: (value) => setState(() => _assignments = value),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: const Text('Cancel')),
        FilledButton(onPressed: _dirty && enabled ? _save : null, child: const Text('Save changes')),
      ],
    );
  }
}
