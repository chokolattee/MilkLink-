import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/records.dart';

/// Reports: choose an assigned report, set its period and filters, then run,
/// print, export or save it. Exports and print documents contain all rows.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  String? _key;
  DateTimeRange _range = DateTimeRange(start: DateTime.now().subtract(const Duration(days: 30)), end: DateTime.now());
  final Map<String, TextEditingController> _text = {
    for (final f in ['facility', 'outpost', 'donor', 'recipient', 'staff', 'batch']) f: TextEditingController(),
  };
  String? _status;
  Map<String, dynamic>? _result;
  bool _running = false;
  String? _error;
  int? _sortColumn;
  bool _sortAsc = true;

  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    _savedVersion.dispose();
    super.dispose();
  }

  List<String> _filtersOf(Map<String, dynamic>? def) => ((def?['filters'] as List?) ?? const []).map((e) => '$e').toList();

  Map<String, String> _query(Map<String, dynamic>? def) => reportQuery(
        range: _range,
        supported: _filtersOf(def),
        values: {for (final e in _text.entries) e.key: e.value.text, if (_status != null) 'status': _status!},
      );

  Future<void> _run(Map<String, dynamic>? def) async {
    if (_key == null) return;
    setState(() {
      _running = true;
      _error = null;
      _sortColumn = null;
    });
    try {
      final r = await _api.get('/reports/$_key', query: _query(def));
      if (mounted) setState(() => _result = mapOf(r.data));
    } catch (e) {
      if (mounted) {
        setState(() {
          _result = null;
          _error = errorText(e);
        });
      }
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _export(Map<String, dynamic>? def, String format) async {
    if (_key == null) return;
    // The backend returns a download path signed for 2 minutes.
    await openSignedLink(context, () async {
      final r = await _api.post('/reports/$_key/export', body: {..._query(def), 'format': format});
      return {'url': '${_api.baseUrl}${mapOf(r.data)['path']}'};
    });
  }

  Future<void> _print(Map<String, dynamic>? def) async {
    if (_key == null) return;
    await openSignedLink(context, () async {
      final r = await _api.post('/reports/$_key/print', body: _query(def));
      return {'url': '${_api.baseUrl}${mapOf(r.data)['path']}'};
    });
  }

  /// Saves the report definition, without requiring export permission.
  Future<void> _save(Map<String, dynamic>? def, List<String> formats) async {
    if (_key == null) return;
    final format = formats.isEmpty
        ? null
        : formats.length == 1
            ? formats.first
            : await showDialog<String>(
                context: context,
                builder: (ctx) => SimpleDialog(
                  title: const Text('Save report as'),
                  children: [
                    for (final f in formats)
                      SimpleDialogOption(onPressed: () => Navigator.pop(ctx, f), child: Text(_formatLabels[f] ?? f)),
                  ],
                ),
              );
    if (formats.isNotEmpty && format == null) return;
    try {
      await _api.post('/reports/$_key/save', body: {..._query(def), if (format != null) 'format': format});
      if (!mounted) return;
      showSnack(context, 'Report saved. Find it under Saved reports.');
      _savedVersion.value++;
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  // Bumped after a save so the Saved reports panel reloads.
  final ValueNotifier<int> _savedVersion = ValueNotifier(0);

  static const _formatLabels = {'pdf': 'PDF', 'xlsx': 'Excel', 'csv': 'CSV'};

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(context: context, firstDate: DateTime(now.year - 5), lastDate: now, initialDateRange: _range);
    if (picked != null) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get('/reports')).data),
      builder: (context, catalogue, _) {
        final reports = asMaps(catalogue['reports']);
        final excel = catalogue['excel'] == true;
        final actions = ((catalogue['actions'] as List?) ?? const []).map((e) => '$e').toSet();
        final savedPanel = actions.contains('saved-view')
            ? _SavedReports(api: _api, version: _savedVersion, canDelete: actions.contains('saved-delete'))
            : null;
        if (reports.isEmpty) {
          return PortalPage(title: 'Reports', children: [
            const EmptyState('No reports are available for your account.', icon: Icons.bar_chart),
            if (savedPanel != null) ...[gap, savedPanel],
          ]);
        }
        _key ??= '${reports.first['key']}';
        final def = reports.where((r) => r['key'] == _key).firstOrNull;
        final reportActions = ((def?['actions'] as List?) ?? const []).map((e) => '$e').toSet();
        final canGenerate = reportActions.contains('generate');
        final formats = [
          if (canGenerate && reportActions.contains('export-pdf')) 'pdf',
          if (canGenerate && reportActions.contains('export-excel') && excel) 'xlsx',
          if (canGenerate && reportActions.contains('export-csv')) 'csv',
        ];
        final canFilter = canGenerate;
        final canPrint = canGenerate && reportActions.contains('print');
        final canSave = canGenerate && reportActions.contains('save');
        final filters = _filtersOf(def);
        final statuses = ((def?['statuses'] as List?) ?? const []).map((e) => '$e').toList();

        final list = Panel(
          title: 'Reports',
          padding: const EdgeInsets.symmetric(vertical: MilkLinkSpacing.md),
          child: Column(children: [
            for (final (i, r) in reports.indexed) ...[
              // Category heading when the category changes (the API lists reports in category order).
              if (i == 0 || reports[i - 1]['category'] != r['category'])
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('${r['categoryTitle'] ?? ''}'.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
                  ),
                ),
              ListTile(
                dense: true,
                selected: r['key'] == _key,
                selectedTileColor: MilkLinkColors.paleBlue.withValues(alpha: 0.6),
                title: Text('${r['title']}'),
                onTap: () => setState(() {
                  _key = '${r['key']}';
                  _status = null;
                  _result = null;
                  _error = null;
                }),
              ),
            ],
          ]),
        );

        final form = Panel(
          title: '${def?['title'] ?? ''}',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FormGrid(children: [
              FormSpan(OutlinedButton.icon(
                onPressed: _pickRange,
                icon: const Icon(Icons.date_range),
                label: Text('${formatDate(_range.start)} – ${formatDate(_range.end)}'),
              )),
              // Report filters are available only with Generate permission.
              if (canFilter)
                for (final f in filters.where((f) => f != 'status'))
                  FormSpan(TextField(controller: _text[f], decoration: InputDecoration(labelText: reportFilterLabels[f] ?? f))),
              if (canFilter && filters.contains('status') && statuses.isNotEmpty)
                FormSpan(DropdownButtonFormField<String?>(
                  key: ValueKey('status-$_key'),
                  initialValue: _status,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Status'),
                  items: [
                    const DropdownMenuItem<String?>(value: null, child: Text('Any')),
                    for (final s in statuses) DropdownMenuItem<String?>(value: s, child: Text(statusLabel(s))),
                  ],
                  onChanged: (v) => setState(() => _status = v),
                )),
            ]),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: [
              if (canGenerate)
                FilledButton.icon(
                  onPressed: _running ? null : () => _run(def),
                  icon: const Icon(Icons.play_arrow),
                  label: Text(_running ? 'Running…' : 'Run report'),
                ),
              if (canPrint)
                OutlinedButton.icon(onPressed: () => _print(def), icon: const Icon(Icons.print_outlined), label: const Text('Print Document')),
              if (formats.contains('csv'))
                OutlinedButton.icon(onPressed: () => _export(def, 'csv'), icon: const Icon(Icons.table_view), label: const Text('Export CSV')),
              if (formats.contains('xlsx'))
                OutlinedButton.icon(onPressed: () => _export(def, 'xlsx'), icon: const Icon(Icons.grid_on), label: const Text('Export Excel')),
              if (formats.contains('pdf'))
                OutlinedButton.icon(onPressed: () => _export(def, 'pdf'), icon: const Icon(Icons.picture_as_pdf), label: const Text('Export PDF')),
              if (canSave)
                OutlinedButton.icon(onPressed: () => _save(def, formats), icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save report')),
            ]),
            if (!canGenerate && reportActions.contains('view')) ...[
              const SizedBox(height: 12),
              const InfoBanner('Your account can see this report but cannot generate or export it. Ask a Super Admin for access.'),
            ],
            const SizedBox(height: 12),
            const InfoBanner('Reports contain personal data protected by RA 10173. Export only what you need and store files securely.'),
          ]),
        );

        return PortalPage(
          title: 'Reports',
          subtitle: 'Each report is built from live records for the period you choose.',
          children: [
            PanelRow(minWidth: 320, flex: const [1, 3], children: [
              list,
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                form,
                if (_error != null) ...[gap, ErrorBanner(_error!)],
                if (_running) ...[gap, const LinearProgressIndicator()],
                if (_result != null) ...[gap, _resultView(_result!)],
              ]),
            ]),
            if (savedPanel != null) ...[gap, savedPanel],
          ],
        );
      },
    );
  }

  Widget _resultView(Map<String, dynamic> result) {
    final columns = asMaps(result['columns']);
    final rows = [...asMaps(result['rows'])];
    final summary = asMaps(result['summary']);
    if (_sortColumn != null && _sortColumn! < columns.length) {
      final key = columns[_sortColumn!]['key'];
      int cmp(dynamic a, dynamic b) {
        if (a == null && b == null) return 0;
        if (a == null) return -1;
        if (b == null) return 1;
        if (a is num && b is num) return a.compareTo(b);
        return '$a'.compareTo('$b');
      }

      rows.sort((a, b) => _sortAsc ? cmp(a[key], b[key]) : cmp(b[key], a[key]));
    }
    return Panel(
      title: '${result['title']}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (summary.isNotEmpty) ...[
          StatLine([for (final s in summary) ('${s['label']}', reportCell(s['value'], 'number'))]),
          const SizedBox(height: 12),
        ],
        if (result['truncated'] == true) const InfoBanner('This report reached the row limit. Narrow the date range or filters for a complete result.'),
        if (rows.length > reportPreviewRows) InfoBanner('Showing the first $reportPreviewRows of ${rows.length} rows. Export the report to see all of them.'),
        if (rows.isEmpty)
          const EmptyState('No records in this period.', icon: Icons.inbox_outlined)
        else
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 44,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 52,
              sortColumnIndex: _sortColumn,
              sortAscending: _sortAsc,
              headingRowColor: WidgetStatePropertyAll(MilkLinkColors.paleBlue.withValues(alpha: 0.6)),
              columns: [
                for (final c in columns)
                  DataColumn(
                    label: Text('${c['label']}'),
                    numeric: c['type'] == 'number' || c['type'] == 'percent',
                    onSort: (i, asc) => setState(() {
                      _sortColumn = i;
                      _sortAsc = asc;
                    }),
                  ),
              ],
              rows: [
                for (final r in rows.take(reportPreviewRows))
                  DataRow(cells: [for (final c in columns) DataCell(Text(reportCell(r[c['key']], c['type'] as String?)))]),
              ],
            ),
          ),
      ]),
    );
  }
}

/// The signed-in account's own saved reports. Opening one rebuilds the file
/// from live records with the saved report, period and filters; nothing else
/// is stored. Delete appears only with the "Delete saved reports" action.
class _SavedReports extends StatefulWidget {
  const _SavedReports({required this.api, required this.version, required this.canDelete});
  final ApiClient api;
  final ValueListenable<int> version;
  final bool canDelete;

  @override
  State<_SavedReports> createState() => _SavedReportsState();
}

class _SavedReportsState extends State<_SavedReports> {
  List<Map<String, dynamic>>? _items;
  String? _error;

  static const _formatLabels = {'pdf': 'PDF', 'xlsx': 'Excel', 'csv': 'CSV'};

  @override
  void initState() {
    super.initState();
    widget.version.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    widget.version.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.api.get('/reports/saved');
      if (mounted) {
        setState(() {
          _items = asMaps(r.data);
          _error = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  Future<void> _download(Map<String, dynamic> s) async {
    await openSignedLink(context, () async {
      final r = await widget.api.post('/reports/saved/${s['_id']}/export');
      return {'url': '${widget.api.baseUrl}${mapOf(r.data)['path']}'};
    });
  }

  Future<void> _print(Map<String, dynamic> s) async {
    await openSignedLink(context, () async {
      final r = await widget.api.post('/reports/saved/${s['_id']}/print');
      return {'url': '${widget.api.baseUrl}${mapOf(r.data)['path']}'};
    });
  }

  Future<void> _delete(Map<String, dynamic> s) async {
    final ok = await confirmDialog(context,
        title: 'Delete saved report?', message: '"${s['title']}" is removed from your saved reports. Records are not affected.', confirm: 'Delete');
    if (!ok) return;
    try {
      await widget.api.delete('/reports/saved/${s['_id']}');
      if (mounted) showSnack(context, 'Saved report deleted.');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  String _filtersText(Map<String, dynamic> s) {
    final f = mapOf(s['filters']);
    final extra = f.entries.where((e) => e.key != 'from' && e.key != 'to' && '${e.value}'.isNotEmpty);
    return extra.isEmpty ? 'No filters' : extra.map((e) => '${reportFilterLabels[e.key] ?? e.key}: ${e.value}').join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _items;
    return Panel(
      title: 'Saved reports',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (_error != null) ErrorBanner(_error!),
        if (items == null && _error == null) const LinearProgressIndicator(),
        if (items != null && items.isEmpty) const EmptyState('You have no saved reports yet.', icon: Icons.bookmarks_outlined),
        for (final s in items ?? const <Map<String, dynamic>>[])
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(s['format'] == 'pdf' ? Icons.picture_as_pdf : Icons.grid_on, color: MilkLinkColors.primary),
            title: Text('${s['title']}'),
            subtitle: Text(
              '${formatDate(parseDate(s['rangeFrom']))} – ${formatDate(parseDate(s['rangeTo']))} · ${_filtersText(s)}\n'
              'Generated ${when(s['generatedAt'])} · ${_formatLabels[s['format']] ?? s['format']} · ${s['rows'] ?? 0} rows',
              style: theme.textTheme.bodySmall,
            ),
            isThreeLine: true,
            trailing: Wrap(spacing: 4, children: [
              if (((s['formats'] as List?) ?? const []).contains(s['format']))
                IconButton(tooltip: 'Download', icon: const Icon(Icons.download), onPressed: () => _download(s)),
              if (s['canPrint'] == true)
                IconButton(tooltip: 'Print Document', icon: const Icon(Icons.print_outlined), onPressed: () => _print(s)),
              if (widget.canDelete && s['canDelete'] == true)
                IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, color: MilkLinkColors.error), onPressed: () => _delete(s)),
            ]),
          ),
      ]),
    );
  }
}
