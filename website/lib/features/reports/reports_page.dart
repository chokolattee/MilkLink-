import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/records.dart';

/// Reports: choose a report from the catalogue the backend allows for this
/// account, set the period and filters, run it, and export CSV, Excel or PDF.
/// Exports always contain the full report; the screen shows a preview.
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
        if (reports.isEmpty) {
          return const PortalPage(title: 'Reports', children: [EmptyState('No reports are available for your account.', icon: Icons.bar_chart)]);
        }
        _key ??= '${reports.first['key']}';
        final def = reports.where((r) => r['key'] == _key).firstOrNull;
        final filters = _filtersOf(def);
        final statuses = ((def?['statuses'] as List?) ?? const []).map((e) => '$e').toList();

        final list = Panel(
          title: 'Reports',
          padding: const EdgeInsets.symmetric(vertical: MilkLinkSpacing.md),
          child: Column(children: [
            for (final r in reports)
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
          ]),
        );

        final form = Panel(
          title: '${def?['title'] ?? ''}',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FormGrid(children: [
              FormSpan(OutlinedButton.icon(
                onPressed: _pickRange,
                icon: const Icon(Icons.date_range),
                label: Text('${formatDate(_range.start)} â€“ ${formatDate(_range.end)}'),
              )),
              for (final f in filters.where((f) => f != 'status'))
                FormSpan(TextField(controller: _text[f], decoration: InputDecoration(labelText: reportFilterLabels[f] ?? f))),
              if (filters.contains('status') && statuses.isNotEmpty)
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
              FilledButton.icon(
                onPressed: _running ? null : () => _run(def),
                icon: const Icon(Icons.play_arrow),
                label: Text(_running ? 'Runningâ€¦' : 'Run report'),
              ),
              OutlinedButton.icon(onPressed: () => _export(def, 'csv'), icon: const Icon(Icons.table_view), label: const Text('Export CSV')),
              if (excel) OutlinedButton.icon(onPressed: () => _export(def, 'xlsx'), icon: const Icon(Icons.grid_on), label: const Text('Export Excel')),
              OutlinedButton.icon(onPressed: () => _export(def, 'pdf'), icon: const Icon(Icons.picture_as_pdf), label: const Text('Export PDF')),
            ]),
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
