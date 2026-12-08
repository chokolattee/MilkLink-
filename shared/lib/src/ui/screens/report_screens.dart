import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

/// Labels for the filters a report may accept (keys match the backend).
const reportFilterLabels = {
  'facility': 'Facility',
  'outpost': 'Outpost',
  'donor': 'Donor code',
  'recipient': 'Recipient code',
  'staff': 'Staff username',
  'batch': 'Batch number',
  'status': 'Status',
};

/// Rows shown on screen. Exports always contain the full report.
const reportPreviewRows = 200;

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Builds the query for a report: the date range plus only the filters the report supports.
Map<String, String> reportQuery({
  required DateTimeRange range,
  required List<String> supported,
  required Map<String, String> values,
}) {
  return {
    'from': _day(range.start),
    'to': _day(range.end),
    for (final f in supported)
      if ((values[f] ?? '').trim().isNotEmpty) f: values[f]!.trim(),
  };
}

/// Formats a report cell the same way the exports do.
String reportCell(dynamic value, String? type) {
  if (value == null || value == '') return '';
  switch (type) {
    case 'date':
      return formatDate(parseDate(value));
    case 'datetime':
      return formatDateTime(parseDate(value));
    case 'percent':
      return value is num ? '${(value * 10).round() / 10}%' : '';
    case 'number':
      return value is num ? (value == value.roundToDouble() ? value.toInt().toString() : value.toString()) : '$value';
    default:
      return '$value';
  }
}

class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

class _ReportsScreenState extends State<ReportsScreen> {
  List<Map<String, dynamic>> _reports = [];
  bool _excel = false;
  String? _key;
  DateTimeRange _range = DateTimeRange(start: DateTime.now().subtract(const Duration(days: 30)), end: DateTime.now());
  final Map<String, TextEditingController> _text = {for (final f in ['facility', 'outpost', 'donor', 'recipient', 'staff', 'batch']) f: TextEditingController()};
  String? _status;
  Map<String, dynamic>? _result;
  bool _loading = true;
  bool _running = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCatalogue();
  }

  @override
  void dispose() {
    for (final c in _text.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic>? get _def => _reports.where((r) => r['key'] == _key).firstOrNull;
  List<String> get _filters => ((_def?['filters'] as List?) ?? const []).map((e) => '$e').toList();

  Future<void> _loadCatalogue() async {
    try {
      final r = await widget.auth.api.get('/reports');
      final data = Map<String, dynamic>.from(r.data as Map);
      setState(() {
        _reports = asMaps(data['reports']);
        _excel = data['excel'] == true;
        _key = _reports.isEmpty ? null : _reports.first['key'] as String;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Map<String, String> get _query => reportQuery(
        range: _range,
        supported: _filters,
        values: {for (final e in _text.entries) e.key: e.value.text, if (_status != null) 'status': _status!},
      );

  Future<void> _run() async {
    if (_key == null) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/reports/$_key', query: _query);
      setState(() => _result = Map<String, dynamic>.from(r.data as Map));
    } catch (e) {
      setState(() {
        _result = null;
        _error = errorText(e);
      });
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _export(String format) async {
    if (_key == null) return;
    try {
      final r = await widget.auth.api.post('/reports/$_key/export', body: {..._query, 'format': format});
      final path = (r.data as Map)['path'].toString();
      await launchUrl(Uri.parse('${widget.auth.api.baseUrl}$path'), mode: LaunchMode.externalApplication);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _range,
    );
    if (picked != null) setState(() => _range = picked);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_reports.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: _error != null ? ErrorBanner(_error!) : const EmptyState('No reports are available for your account.', icon: Icons.bar_chart),
      );
    }
    final statuses = ((_def?['statuses'] as List?) ?? const []).map((e) => '$e').toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('Reports', style: Theme.of(context).textTheme.headlineMedium),
      const SizedBox(height: 12),
      Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 320,
          child: DropdownButtonFormField<String>(
            initialValue: _key,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Report'),
            items: _reports.map((r) => DropdownMenuItem(value: r['key'] as String, child: Text('${r['title']}'))).toList(),
            onChanged: (v) => setState(() {
              _key = v;
              _status = null;
              _result = null;
            }),
          ),
        ),
        OutlinedButton.icon(
          onPressed: _pickRange,
          icon: const Icon(Icons.date_range),
          label: Text('${formatDate(_range.start)} – ${formatDate(_range.end)}'),
        ),
        for (final f in _filters.where((f) => f != 'status'))
          SizedBox(width: 200, child: TextField(controller: _text[f], decoration: InputDecoration(labelText: reportFilterLabels[f]))),
        if (_filters.contains('status') && statuses.isNotEmpty)
          SizedBox(
            width: 240,
            child: DropdownButtonFormField<String?>(
              // A new key resets the field when another report is chosen.
              key: ValueKey('status-$_key'),
              initialValue: _status,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                const DropdownMenuItem<String?>(value: null, child: Text('Any')),
                ...statuses.map((s) => DropdownMenuItem<String?>(value: s, child: Text(s))),
              ],
              onChanged: (v) => setState(() => _status = v),
            ),
          ),
        FilledButton.icon(
          onPressed: _running ? null : _run,
          icon: const Icon(Icons.play_arrow),
          label: Text(_running ? 'Running…' : 'Run report'),
        ),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, children: [
        TextButton.icon(onPressed: () => _export('csv'), icon: const Icon(Icons.table_view), label: const Text('Export CSV')),
        if (_excel) TextButton.icon(onPressed: () => _export('xlsx'), icon: const Icon(Icons.grid_on), label: const Text('Export Excel')),
        TextButton.icon(onPressed: () => _export('pdf'), icon: const Icon(Icons.picture_as_pdf), label: const Text('Export PDF')),
      ]),
      const InfoBanner('Reports contain personal data protected by RA 10173. Export only what you need and store files securely.'),
      if (_error != null) ErrorBanner(_error!),
      if (_running) const LinearProgressIndicator(),
      if (_result != null) _ReportView(result: _result!),
    ]);
  }
}

class _ReportView extends StatelessWidget {
  const _ReportView({required this.result});
  final Map<String, dynamic> result;

  @override
  Widget build(BuildContext context) {
    final columns = asMaps(result['columns']);
    final rows = asMaps(result['rows']);
    final summary = asMaps(result['summary']);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SizedBox(height: 12),
      Text('${result['title']}', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: summary.map((s) => Chip(label: Text('${s['label']}: ${reportCell(s['value'], 'number')}'))).toList(),
      ),
      if (result['truncated'] == true)
        const InfoBanner('This report reached the row limit. Narrow the date range or filters for a complete result.'),
      if (rows.length > reportPreviewRows)
        InfoBanner('Showing the first $reportPreviewRows of ${rows.length} rows. Export the report to see all of them.'),
      const SizedBox(height: 8),
      if (rows.isEmpty)
        const EmptyState('No records in this period.', icon: Icons.inbox_outlined)
      else
        Card(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              headingRowHeight: 40,
              dataRowMinHeight: 36,
              dataRowMaxHeight: 48,
              columns: columns
                  .map((c) => DataColumn(label: Text('${c['label']}'), numeric: c['type'] == 'number' || c['type'] == 'percent'))
                  .toList(),
              rows: rows
                  .take(reportPreviewRows)
                  .map((r) => DataRow(cells: columns.map((c) => DataCell(Text(reportCell(r[c['key']], c['type'] as String?)))).toList()))
                  .toList(),
            ),
          ),
        ),
    ]);
  }
}
