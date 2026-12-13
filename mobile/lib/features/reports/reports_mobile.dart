import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/components/mobile_records.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

class ReportsMobile extends StatefulWidget {
  const ReportsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<ReportsMobile> createState() => _ReportsMobileState();
}

class _ReportsMobileState extends State<ReportsMobile> {
  final Map<String, TextEditingController> _filters = {
    for (final key in ['facility', 'outpost', 'donor', 'recipient', 'staff', 'batch']) key: TextEditingController(),
  };
  DateTimeRange _range = DateTimeRange(start: DateTime.now().subtract(const Duration(days: 30)), end: DateTime.now());
  Map<String, dynamic>? _catalog;
  Map<String, dynamic>? _result;
  List<Map<String, dynamic>> _saved = [];
  String? _key;
  String? _status;
  String? _error;
  String? _savedError;
  bool _loading = true;
  bool _running = false;

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _loadCatalog();
  }

  @override
  void dispose() {
    for (final controller in _filters.values) {
      controller.dispose();
    }
    super.dispose();
  }

  List<Map<String, dynamic>> get _reports => asMaps(_catalog?['reports']);
  Map<String, dynamic>? get _report => _reports.where((report) => report['key'] == _key).firstOrNull;
  Set<String> get _actions => ((_report?['actions'] as List?) ?? const []).map((action) => '$action').toSet();
  List<String> get _formats => [
        if (_actions.contains('generate') && _actions.contains('export-pdf')) 'pdf',
        if (_actions.contains('generate') && _actions.contains('export-excel') && _catalog?['excel'] == true) 'xlsx',
        if (_actions.contains('generate') && _actions.contains('export-csv')) 'csv',
      ];

  Future<void> _loadCatalog() async {
    try {
      final response = await _api.get('/reports');
      if (!mounted) return;
      setState(() {
        _catalog = mapOf(response.data);
        _key ??= _reports.firstOrNull?['key']?.toString();
        _loading = false;
        _error = null;
      });
      if (((_catalog?['actions'] as List?) ?? const []).contains('saved-view')) _loadSaved();
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = errorText(e);
        });
      }
    }
  }

  Future<void> _loadSaved() async {
    try {
      final response = await _api.get('/reports/saved');
      if (mounted) {
        setState(() {
          _saved = asMaps(response.data);
          _savedError = null;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _savedError = errorText(e));
    }
  }

  Map<String, String> _query() => reportQuery(
        range: _range,
        supported: ((_report?['filters'] as List?) ?? const []).map((filter) => '$filter').toList(),
        values: {
          for (final entry in _filters.entries) entry.key: entry.value.text,
          if (_status != null) 'status': _status!,
        },
      );

  Future<void> _run() async {
    if (_key == null) return;
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final response = await _api.get('/reports/$_key', query: _query());
      if (mounted) setState(() => _result = mapOf(response.data));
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

  Future<void> _openDocument(String path) async {
    await openSignedLink(context, () async {
      final response = await _api.post(path, body: _query());
      return {'url': '${_api.baseUrl}${mapOf(response.data)['path']}'};
    });
  }

  Future<void> _export(String format) async {
    if (_key == null) return;
    await openSignedLink(context, () async {
      final response = await _api.post('/reports/$_key/export', body: {..._query(), 'format': format});
      return {'url': '${_api.baseUrl}${mapOf(response.data)['path']}'};
    });
  }

  Future<void> _print() async {
    if (_key != null) await _openDocument('/reports/$_key/print');
  }

  Future<void> _save() async {
    if (_key == null) return;
    final formats = _formats;
    final format = formats.isEmpty
        ? null
        : formats.length == 1
            ? formats.first
            : await showDialog<String>(
                context: context,
                builder: (context) => SimpleDialog(
                  title: const Text('Save report as'),
                  children: [
                    for (final value in formats)
                      SimpleDialogOption(onPressed: () => Navigator.pop(context, value), child: Text(_formatLabel(value))),
                  ],
                ),
              );
    if (formats.isNotEmpty && format == null) return;
    try {
      await _api.post('/reports/$_key/save', body: {..._query(), if (format != null) 'format': format});
      if (mounted) {
        showSnack(context, 'Report saved.');
        await _loadSaved();
      }
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final range = await showDateRangePicker(
      context: context,
      firstDate: DateTime(now.year - 5),
      lastDate: now,
      initialDateRange: _range,
    );
    if (range != null) setState(() => _range = range);
  }

  Future<void> _downloadSaved(Map<String, dynamic> item) async {
    await openSignedLink(context, () async {
      final response = await _api.post('/reports/saved/${item['_id']}/export');
      return {'url': '${_api.baseUrl}${mapOf(response.data)['path']}'};
    });
  }

  Future<void> _printSaved(Map<String, dynamic> item) async {
    await openSignedLink(context, () async {
      final response = await _api.post('/reports/saved/${item['_id']}/print');
      return {'url': '${_api.baseUrl}${mapOf(response.data)['path']}'};
    });
  }

  Future<void> _deleteSaved(Map<String, dynamic> item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete saved report?'),
        content: Text('"${item['title']}" will be removed from your saved reports.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _api.delete('/reports/saved/${item['_id']}');
      if (mounted) {
        showSnack(context, 'Saved report deleted.');
        await _loadSaved();
      }
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  String _formatLabel(String format) => const {'pdf': 'PDF', 'xlsx': 'Excel', 'csv': 'CSV'}[format] ?? format;

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ListView(padding: const EdgeInsets.all(16), children: [ErrorBanner(_error!)]);
    if (_reports.isEmpty) return ListView(padding: const EdgeInsets.all(16), children: const [EmptyState('No reports are available for your account.', icon: Icons.bar_chart)]);

    final filters = ((_report?['filters'] as List?) ?? const []).map((filter) => '$filter').toList();
    final canGenerate = _actions.contains('generate');
    final statuses = ((_report?['statuses'] as List?) ?? const []).map((status) => '$status').toList();
    final savedActions = ((_catalog?['actions'] as List?) ?? const []).map((action) => '$action').toSet();

    return ListView(padding: const EdgeInsets.all(16), children: [
      DropdownButtonFormField<String>(
        initialValue: _key,
        isExpanded: true,
        decoration: const InputDecoration(labelText: 'Report'),
        items: [
          for (final report in _reports)
            DropdownMenuItem(
              value: '${report['key']}',
              child: Text('${report['categoryTitle']} · ${report['title']}', overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (value) => setState(() {
          _key = value;
          _status = null;
          _result = null;
          _error = null;
        }),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        onPressed: _pickRange,
        icon: const Icon(Icons.date_range),
        label: Text('${formatDate(_range.start)} – ${formatDate(_range.end)}'),
      ),
      if (canGenerate)
        for (final filter in filters.where((filter) => filter != 'status'))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextField(
              controller: _filters[filter],
              decoration: InputDecoration(labelText: reportFilterLabels[filter] ?? filter),
            ),
          ),
      if (canGenerate && filters.contains('status') && statuses.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: DropdownButtonFormField<String?>(
            initialValue: _status,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              const DropdownMenuItem<String?>(value: null, child: Text('Any')),
              for (final status in statuses) DropdownMenuItem<String?>(value: status, child: Text(statusLabel(status))),
            ],
            onChanged: (value) => setState(() => _status = value),
          ),
        ),
      const SizedBox(height: 12),
      Wrap(spacing: 8, runSpacing: 8, children: [
        if (canGenerate)
          FilledButton.icon(
            onPressed: _running ? null : _run,
            icon: const Icon(Icons.play_arrow),
            label: Text(_running ? 'Running…' : 'Run report'),
          ),
        if (canGenerate && _actions.contains('print'))
          OutlinedButton.icon(onPressed: _print, icon: const Icon(Icons.print_outlined), label: const Text('Print Document')),
        for (final format in _formats)
          OutlinedButton.icon(
            onPressed: () => _export(format),
            icon: Icon(format == 'pdf' ? Icons.picture_as_pdf : Icons.table_view),
            label: Text('Export ${_formatLabel(format)}'),
          ),
        if (canGenerate && _actions.contains('save'))
          OutlinedButton.icon(onPressed: _save, icon: const Icon(Icons.bookmark_add_outlined), label: const Text('Save report')),
      ]),
      if (!canGenerate && _actions.contains('view')) ...[
        const SizedBox(height: 12),
        const InfoBanner('You can view this report but cannot generate or export it.'),
      ],
      if (_error != null) ...[const SizedBox(height: 12), ErrorBanner(_error!)],
      if (_running) ...[const SizedBox(height: 12), const LinearProgressIndicator()],
      if (_result != null) ...[const SizedBox(height: 16), _resultPanel(_result!)],
      if (savedActions.contains('saved-view')) ...[
        const SizedBox(height: 16),
        _savedPanel(savedActions),
      ],
    ]);
  }

  Widget _resultPanel(Map<String, dynamic> report) {
    final columns = asMaps(report['columns']);
    final rows = asMaps(report['rows']);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${report['title']}', style: Theme.of(context).textTheme.titleMedium),
          if (report['truncated'] == true) const InfoBanner('Report reached its row limit. Narrow the date range or filters.'),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              columns: [for (final column in columns) DataColumn(label: Text('${column['label']}'))],
              rows: [
                for (final row in rows.take(reportPreviewRows))
                  DataRow(cells: [
                    for (final column in columns)
                      DataCell(Text(reportCell(row[column['key']], column['type'] as String?))),
                  ]),
              ],
            ),
          ),
        ]),
      ),
    );
  }

  Widget _savedPanel(Set<String> actions) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Saved reports', style: Theme.of(context).textTheme.titleMedium),
          if (_savedError != null) ErrorBanner(_savedError!),
          if (_saved.isEmpty && _savedError == null) const Text('You have no saved reports yet.'),
          for (final item in _saved) ...[
            const Divider(),
            ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${item['title']}'),
              subtitle: Text('${_formatDate(item['rangeFrom'])} – ${_formatDate(item['rangeTo'])} · ${item['rows'] ?? 0} rows'),
              trailing: Wrap(spacing: 0, children: [
                if (((item['formats'] as List?) ?? const []).contains(item['format']))
                  IconButton(tooltip: 'Download', onPressed: () => _downloadSaved(item), icon: const Icon(Icons.download)),
                if (item['canPrint'] == true)
                  IconButton(tooltip: 'Print Document', onPressed: () => _printSaved(item), icon: const Icon(Icons.print_outlined)),
                if (actions.contains('saved-delete') && item['canDelete'] == true)
                  IconButton(tooltip: 'Delete', onPressed: () => _deleteSaved(item), icon: const Icon(Icons.delete_outline)),
              ]),
            ),
          ],
        ]),
      ),
    );
  }

  String _formatDate(dynamic value) => formatDate(parseDate(value));
}
