import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

String _stage(dynamic s) => batchStatusLabels['$s'] ?? '$s';

/// All pasteurization batches with stage filter, search and sorting.
class BatchesPage extends StatefulWidget {
  const BatchesPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchesPage> createState() => _BatchesPageState();
}

class _BatchesPageState extends State<BatchesPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/batches', sortKey: 'createdAt')..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Milk Batches',
      subtitle: 'Pasteurization batches from draft to final approval.',
      actions: [
        if (widget.auth.user!.can(['pasteurization.manage']))
          FilledButton.icon(onPressed: () => milkLinkGo(context, '/app/batches/new'), icon: const Icon(Icons.add), label: const Text('New batch')),
      ],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Batch number or bag code',
          filters: [FilterOption('status', 'Stage', batchStatusLabels.keys.toList(), labels: batchStatusLabels)],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No batches yet.',
          onRowTap: (r) => milkLinkGo(context, '/app/batches/${r['_id']}'),
          columns: [
            TableCol.field('Batch', 'batchNumber', sortKey: 'batchNumber'),
            TableCol('Created', (r) => Text(day(r['createdAt'])), sortKey: 'createdAt', text: (r) => day(r['createdAt'])),
            TableCol('Created by', (r) => Text('${mapOf(r['createdBy'])['fullName'] ?? '—'}'), text: (r) => '${mapOf(r['createdBy'])['fullName'] ?? ''}'),
            TableCol.field('Bottles', 'bottleCount', numeric: true),
            TableCol('Volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
            TableCol('Stage', (r) => Align(alignment: Alignment.centerLeft, child: StatusBadge(_stage(r['status']))), sortKey: 'status',
                text: (r) => _stage(r['status'])),
          ],
          rowActions: [RowAction('Open batch', Icons.open_in_new, (r) => milkLinkGo(context, '/app/batches/${r['_id']}'))],
        ),
      ],
    );
  }
}

// ============================================================ new batch

/// Builds a batch: select cleared bags awaiting pasteurization and pour them,
/// whole, into bottles with a measured fill volume.
class BatchCreatePage extends StatefulWidget {
  const BatchCreatePage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchCreatePage> createState() => _BatchCreatePageState();
}

class _BatchCreatePageState extends State<BatchCreatePage> {
  List<Map<String, dynamic>> _available = [];
  final Set<String> _selected = {};
  final List<PlannedBottle> _bottles = [];
  final _notes = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.auth.api.get('/batches/eligible-bags');
      if (mounted) setState(() => _available = asMaps(r.data));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Set<String> get _used => {for (final b in _bottles) ...b.bags.map((x) => '${x['_id']}')};

  void _addBottle() {
    final bags = _available.where((b) => _selected.contains('${b['_id']}')).toList();
    if (bags.isEmpty) return;
    final bottle = PlannedBottle(bags, 0);
    bottle.volumeMl = bottle.poured > maxBottleMl ? maxBottleMl : bottle.poured;
    setState(() {
      _bottles.add(bottle);
      _selected.clear();
    });
  }

  Future<void> _save() async {
    final errors = plannedBottleErrors(_bottles);
    if (errors.isNotEmpty) {
      setState(() => _error = errors.join('\n'));
      return;
    }
    final total = _bottles.fold<num>(0, (s, b) => s + b.volumeMl);
    final ok = await confirmDialog(context,
        title: 'Create batch?', message: '${_bottles.length} bottle(s), ${formatMl(total)}. The bags will move to Processing.', confirm: 'Create');
    if (!ok) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.post('/batches', body: {
        'bottles': [
          for (final b in _bottles) {'volumeMl': b.volumeMl, 'inventoryIds': b.bags.map((x) => x['_id']).toList()},
        ],
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      });
      if (mounted) milkLinkGo(context, '/app/batches/${mapOf(r.data)['_id']}');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final used = _used;
    final free = _available.where((b) => !used.contains('${b['_id']}')).toList();
    final selectedMl = free.where((b) => _selected.contains('${b['_id']}')).fold<num>(0, (s, b) => s + ((b['currentVolumeMl'] as num?) ?? 0));
    final total = _bottles.fold<num>(0, (s, b) => s + b.volumeMl);

    final bagsPanel = Panel(
      title: 'Available bags (${free.length})',
      trailing: FilledButton.icon(
        onPressed: _selected.isEmpty || _bottles.length >= maxBottles ? null : _addBottle,
        icon: const Icon(Icons.local_drink),
        label: Text('Pour ${_selected.length} into a bottle (${formatMl(selectedMl)})'),
      ),
      child: Column(children: [
        if (_loading) const LinearProgressIndicator(),
        if (!_loading && free.isEmpty) const EmptyState('No more eligible bags.'),
        for (final b in free)
          CheckboxListTile(
            dense: true,
            value: _selected.contains('${b['_id']}'),
            onChanged: (v) => setState(() => v == true ? _selected.add('${b['_id']}') : _selected.remove('${b['_id']}')),
            title: Text('${b['bagCode']} · ${ml(b['currentVolumeMl'])}'),
            subtitle: Text('${mapOf(b['donation'])['donationCode'] ?? ''} · ${b['facility']} / ${b['storageUnit']} · stored ${day(b['storageDate'])}'),
          ),
      ]),
    );

    final bottlesPanel = Panel(
      title: 'Bottles (${_bottles.length}/$maxBottles) · ${formatMl(total)}',
      child: Column(children: [
        if (_bottles.isEmpty) const Text('Select bags on the left, then pour them into a bottle.'),
        for (var i = 0; i < _bottles.length; i++)
          ListTile(
            key: ObjectKey(_bottles[i]),
            contentPadding: EdgeInsets.zero,
            title: Text('Bottle ${i + 1}: ${_bottles[i].bags.map((x) => x['bagCode']).join(', ')}'),
            subtitle: Text('Bags hold ${formatMl(_bottles[i].poured)}'),
            trailing: Row(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                width: 110,
                child: TextFormField(
                  initialValue: '${_bottles[i].volumeMl}',
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(labelText: 'Fill (mL)'),
                  onChanged: (v) => setState(() => _bottles[i].volumeMl = num.tryParse(v.trim()) ?? 0),
                ),
              ),
              IconButton(tooltip: 'Remove bottle', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bottles.removeAt(i))),
            ]),
          ),
        const SizedBox(height: 8),
        TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
      ]),
    );

    return PortalPage(
      title: 'New Batch',
      subtitle: 'Only bags awaiting pasteurization whose donor screening is Cleared are listed. Each bag goes whole into one bottle '
          '(at most $maxBottleMl mL per bottle, $maxBottles bottles per batch).',
      actions: [
        OutlinedButton(onPressed: () => milkLinkGo(context, Modules.batches.path), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: _bottles.isEmpty || _saving ? null : _save,
          icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
          label: const Text('Create batch'),
        ),
      ],
      children: [
        if (_error != null) ...[ErrorBanner(_error!), gap],
        PanelRow(children: [bagsPanel, bottlesPanel]),
      ],
    );
  }
}

// ============================================================ batch detail

/// One batch: stage records, bottles and history, with the next step the user may record.
class BatchWorkspace extends StatefulWidget {
  const BatchWorkspace({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<BatchWorkspace> createState() => _BatchWorkspaceState();
}

class _BatchWorkspaceState extends State<BatchWorkspace> {
  bool _busy = false;
  ApiClient get _api => widget.auth.api;

  Future<void> _call(Future<void> Function() reload, Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showSnack(context, done);
      await reload();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _step(Future<void> Function() reload, String path, String title, List<String> outcomes, String field,
      {bool needsUnit = false, bool approval = false}) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _StepDialog(
          api: _api,
          title: title,
          outcomes: outcomes,
          field: field,
          needsUnit: needsUnit,
          approval: approval,
          labTests: path.endsWith('-pasteurization'),
          machine: path == 'pasteurization'),
    );
    if (body == null) return;
    await _call(reload, () => _api.post('/batches/${widget.id}/$path', body: body), 'Saved.');
  }

  List<Widget> _actions(String status, Future<void> Function() reload) {
    final u = widget.auth.user!;
    final past = u.can(['pasteurization.manage']);
    final lab = u.can(['laboratory.manage']);
    Widget step(String label, String path, List<String> outcomes, String field, {bool needsUnit = false, bool approval = false}) =>
        FilledButton(
          onPressed: _busy ? null : () => _step(reload, path, label, outcomes, field, needsUnit: needsUnit, approval: approval),
          child: Text(label),
        );
    return [
      if (status == 'Draft' && past) ...[
        FilledButton(
          onPressed: _busy ? null : () => _call(reload, () => _api.post('/batches/${widget.id}/start'), 'Batch started.'),
          child: const Text('Start processing'),
        ),
        OutlinedButton(
          onPressed: _busy
              ? null
              : () async {
                  final ok = await confirmDialog(context, title: 'Delete draft?', message: 'The bags return to Awaiting pasteurization.', confirm: 'Delete');
                  if (!ok) return;
                  try {
                    await _api.delete('/batches/${widget.id}');
                    if (mounted) milkLinkGo(context, Modules.batches.path);
                  } catch (e) {
                    if (mounted) showSnack(context, errorText(e));
                  }
                },
          child: const Text('Delete draft'),
        ),
      ],
      if (status == 'PrePasteurizationTesting' && lab) step('Pre-pasteurization test', 'pre-pasteurization', ['Passed', 'Failed'], 'result'),
      if (status == 'Pasteurization' && past) step('Pasteurization', 'pasteurization', ['Completed', 'Failed'], 'status'),
      if (status == 'PostPasteurizationTesting' && lab) step('Post-pasteurization test', 'post-pasteurization', ['Passed', 'Failed'], 'result'),
      if (status == 'Cooling' && past) step('Cooling', 'cooling', ['Completed', 'Failed'], 'status', needsUnit: true),
      if (status == 'PendingApproval' && u.canDo('batches', 'approve')) step('Final approval', 'approval', ['Approved', 'Rejected'], 'decision', approval: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get('/batches/${widget.id}')).data),
      builder: (context, b, reload) {
        final status = '${b['status']}';
        final p = mapOf(b['processing']);
        final actions = _actions(status, reload);
        final inventory = asMaps(b['bottleInventory']);

        Widget stage(String title, dynamic rec, String key) {
          final r = mapOf(rec);
          final who = mapOf(r['recordedBy'])['fullName'] ?? mapOf(r['approvedBy'])['fullName'];
          return ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text(title),
            subtitle: Text([
              if (r['date'] != null || r['approvedAt'] != null) when(r['date'] ?? r['approvedAt']),
              if (who != null) '$who',
              if (labTestsSummary(r).isNotEmpty) labTestsSummary(r),
              if (pasteurizationSummary(r).isNotEmpty) pasteurizationSummary(r),
              if (r['notes'] != null) '${r['notes']}',
            ].join(' · ')),
            trailing: StatusBadge('${r[key] ?? 'Pending'}'),
          );
        }

        return DetailWorkspace(
          title: '${b['batchNumber']}',
          subtitle: '${b['bottleCount']} bottle(s) · ${ml(b['totalVolumeMl'])}',
          status: _stage(status),
          onBack: () => milkLinkGo(context, Modules.batches.path),
          actions: actions,
          main: [
            if (_busy) const LinearProgressIndicator(),
            if (actions.isEmpty && status != 'Approved' && status != 'Rejected') const InfoBanner('Waiting for the next stage by authorized staff.'),
            Panel(
              title: 'Bottles',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Bottle')),
                    DataColumn(label: Text('Volume'), numeric: true),
                    DataColumn(label: Text('Bags')),
                    DataColumn(label: Text('Inventory')),
                  ],
                  rows: [
                    for (final bt in asMaps(b['bottles']))
                      DataRow(cells: [
                        DataCell(Text('${bt['bottleNumber']}')),
                        DataCell(Text(ml(bt['volumeMl']))),
                        DataCell(Text(asMaps(bt['bags']).map((x) => '${x['bagCode']} (${ml(x['volumeMl'])})').join(', '))),
                        DataCell(() {
                          final inv = inventory.where((i) => i['bottleNumber'] == bt['bottleNumber']).toList();
                          return inv.isEmpty
                              ? const Text('—')
                              : StatusBadge('${storageStatusLabels[inv.first['status']] ?? inv.first['status']}');
                        }()),
                      ]),
                  ],
                ),
              ),
            ),
            Panel(
              title: 'Source donations',
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                for (final d in asMaps(b['donations']))
                  ActionChip(
                    avatar: const Icon(Icons.open_in_new, size: 16),
                    label: Text([
                      '${d['donationCode']}',
                      if (d['donor'] is Map) '${d['donor']['donorCode']}',
                    ].join(' · ')),
                    onPressed: () => milkLinkGo(context, '${Modules.donations.path}/${d['_id'] ?? d['id']}'),
                  ),
              ]),
            ),
            Panel(
              title: 'Details',
              child: FieldList([
                ('Created', when(b['createdAt'])),
                ('Notes', b['notes']?.toString()),
              ]),
            ),
          ],
          side: [
            Panel(
              title: 'Stages',
              child: Column(children: [
                stage('Pre-pasteurization test', p['prePasteurization'], 'result'),
                stage('Pasteurization', p['pasteurization'], 'status'),
                stage('Post-pasteurization test', p['postPasteurization'], 'result'),
                stage('Cooling', p['cooling'], 'status'),
                stage('Final approval', p['finalApproval'], 'status'),
              ]),
            ),
            Panel(
              title: 'History',
              child: StatusTimeline([
                for (final h in asMaps(b['statusHistory']))
                  TimelineStep(
                    '${h['from'] != null ? '${_stage(h['from'])} → ' : ''}${_stage(h['to'])}',
                    done: true,
                    at: parseDate(h['at']),
                    note: [if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · '),
                  ),
              ]),
            ),
          ],
        );
      },
    );
  }
}

class _StepDialog extends StatefulWidget {
  const _StepDialog(
      {required this.api,
      required this.title,
      required this.outcomes,
      required this.field,
      this.needsUnit = false,
      this.approval = false,
      this.labTests = false,
      this.machine = false});
  final ApiClient api;
  final String title;
  final List<String> outcomes;
  final String field;
  final bool needsUnit;
  final bool approval;
  final bool labTests;
  final bool machine;

  @override
  State<_StepDialog> createState() => _StepDialogState();
}

class _StepDialogState extends State<_StepDialog> {
  String? _outcome;
  final _notes = TextEditingController();
  List<Map<String, dynamic>> _units = [];
  String? _unitId;
  DateTime? _expires;
  final List<LabTestEntry> _tests = [LabTestEntry()];
  final _machine = TextEditingController();
  final _temp = TextEditingController();
  final _hold = TextEditingController();

  String? get _stepError {
    if (widget.labTests) return labStepError(_outcome, _tests);
    if (widget.machine) return pasteurizationError(_outcome, machine: _machine.text, temperature: _temp.text, hold: _hold.text);
    return null;
  }

  Widget _testRow(int i) {
    final t = _tests[i];
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(children: [
        Expanded(
          flex: 3,
          child: TextFormField(
            initialValue: t.name,
            decoration: InputDecoration(labelText: 'Test ${i + 1} name'),
            onChanged: (v) => setState(() => t.name = v),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: DropdownButtonFormField<String>(
            initialValue: t.result,
            decoration: const InputDecoration(labelText: 'Result'),
            items: const [DropdownMenuItem(value: 'Passed', child: Text('Passed')), DropdownMenuItem(value: 'Failed', child: Text('Failed'))],
            onChanged: (v) => setState(() => t.result = v),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: TextFormField(
            initialValue: t.reference,
            decoration: const InputDecoration(labelText: 'Lab ref. (optional)'),
            onChanged: (v) => t.reference = v,
          ),
        ),
        IconButton(
          tooltip: 'Remove test',
          icon: const Icon(Icons.delete_outline),
          onPressed: _tests.length == 1 ? null : () => setState(() => _tests.removeAt(i)),
        ),
      ]),
    );
  }

  @override
  void initState() {
    super.initState();
    if (widget.needsUnit) {
      widget.api.get('/storage-units').then((r) {
        if (mounted) setState(() => _units = asMaps(r.data));
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    _machine.dispose();
    _temp.dispose();
    _hold.dispose();
    super.dispose();
  }

  bool get _positive => _outcome == widget.outcomes.first;

  bool get _valid {
    if (_outcome == null) return false;
    if (_stepError != null) return false;
    if (widget.needsUnit && _positive && _unitId == null) return false;
    if (widget.approval && _positive && _expires == null) return false;
    if (widget.approval && !_positive && _notes.text.trim().isEmpty) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    int rank(Map u) => u['purpose'] == 'PasteurizedStorage' ? 0 : 1;
    final units = [..._units]..sort((a, b) => rank(a).compareTo(rank(b)));
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const InfoBanner("Record the result decided under the milk bank's official protocol. A failed or rejected result rejects the whole batch."),
            SegmentedButton<String>(
              emptySelectionAllowed: true,
              segments: [for (final o in widget.outcomes) ButtonSegment(value: o, label: Text(o))],
              selected: {if (_outcome != null) _outcome!},
              onSelectionChanged: (s) => setState(() => _outcome = s.isEmpty ? null : s.first),
            ),
            const SizedBox(height: 12),
            if (widget.labTests) ...[
              Text('Tests run', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 4),
              for (var i = 0; i < _tests.length; i++) _testRow(i),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  icon: const Icon(Icons.add),
                  label: const Text('Add test'),
                  onPressed: _tests.length >= 20 ? null : () => setState(() => _tests.add(LabTestEntry())),
                ),
              ),
            ],
            if (widget.machine && _positive) ...[
              TextField(controller: _machine, decoration: const InputDecoration(labelText: 'Pasteurizer / machine'), onChanged: (_) => setState(() {})),
              Row(children: [
                Expanded(
                  child: TextField(
                      controller: _temp,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Recorded temperature (°C)'),
                      onChanged: (_) => setState(() {})),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                      controller: _hold,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Holding time (minutes)'),
                      onChanged: (_) => setState(() {})),
                ),
              ]),
              const SizedBox(height: 8),
            ],
            if (_outcome != null && _stepError != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_stepError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              ),
            if (widget.needsUnit && _positive)
              DropdownButtonFormField<String>(
                initialValue: _unitId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Freezer for the cooled bottles'),
                items: [for (final u in units) DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} · ${u['name']} (${u['purpose']})'))],
                onChanged: (v) => setState(() => _unitId = v),
              ),
            if (widget.approval && _positive)
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(_expires == null ? 'Expiration date (from the official protocol)' : 'Expires ${formatDate(_expires)}'),
                onPressed: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(
                      context: context,
                      initialDate: now.add(const Duration(days: 1)),
                      firstDate: now.add(const Duration(days: 1)),
                      lastDate: now.add(const Duration(days: 730)));
                  if (d != null) setState(() => _expires = d);
                },
              ),
            TextField(
              controller: _notes,
              maxLength: 2000,
              maxLines: 3,
              decoration: InputDecoration(labelText: widget.approval && !_positive && _outcome != null ? 'Reason (required)' : 'Notes (optional)'),
              onChanged: (_) => setState(() {}),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _valid
              ? () => Navigator.pop(context, {
                    widget.field: _outcome,
                    if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                    if (widget.needsUnit && _positive) 'storageUnitId': _unitId,
                    if (widget.labTests) 'tests': [for (final t in _tests) t.toJson()],
                    if (widget.machine && _positive) ...{
                      'machine': _machine.text.trim(),
                      'temperatureC': double.parse(_temp.text.trim()),
                      'holdMinutes': double.parse(_hold.text.trim()),
                    },
                    if (widget.approval && _positive)
                      'expirationDate': DateTime(_expires!.year, _expires!.month, _expires!.day, 23, 59).toUtc().toIso8601String(),
                  })
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
