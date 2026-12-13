import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import 'collection_mobile.dart';

String batchStage(dynamic s) => batchStatusLabels['$s'] ?? '$s';

enum BatchView { all, laboratory, pasteurization }

/// Statuses offered in each batch view's filter, and the one shown first.
const batchViewStatuses = <BatchView, (List<String>, String?)>{
  BatchView.all: (['Draft', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling', 'PendingApproval', 'Approved', 'Rejected'], null),
  BatchView.laboratory: (['PrePasteurizationTesting', 'PostPasteurizationTesting', 'Cooling', 'PendingApproval', 'Approved', 'Rejected'], 'PrePasteurizationTesting'),
  BatchView.pasteurization: (['Draft', 'Pasteurization', 'Cooling', 'PendingApproval', 'Approved', 'Rejected'], 'Pasteurization'),
};

class BatchesMobile extends StatefulWidget {
  const BatchesMobile({super.key, required this.auth, this.view = BatchView.all});
  final AuthController auth;
  final BatchView view;

  @override
  State<BatchesMobile> createState() => _BatchesMobileState();
}

class _BatchesMobileState extends State<BatchesMobile> {
  late final MobileListQuery _q = MobileListQuery.get(
    widget.auth.api,
    '/batches',
    sortKey: 'createdAt',
    filters: {if (batchViewStatuses[widget.view]!.$2 != null) 'status': batchViewStatuses[widget.view]!.$2!},
  );

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = widget.view != BatchView.laboratory && widget.auth.user!.can(['pasteurization.manage']);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(onPressed: () => milkLinkGo(context, '/app/batches/new'), icon: const Icon(Icons.add), label: const Text('New batch'))
          : null,
      body: RecordList(
        query: _q,
        searchHint: 'Batch number or bag code',
        emptyMessage: 'No batches match.',
        filters: [MobileFilter('status', 'Stage', batchViewStatuses[widget.view]!.$1, labels: batchStatusLabels)],
        sorts: const [MobileSort('createdAt', 'Newest first'), MobileSort('createdAt', 'Oldest first', ascending: true)],
        itemBuilder: (context, b) => RecordCard(
          title: '${b['batchNumber']}',
          status: batchStage(b['status']),
          lines: [
            (Icons.event, 'Created ${day(b['createdAt'])}${mapOf(b['createdBy'])['fullName'] == null ? '' : ' by ${mapOf(b['createdBy'])['fullName']}'}'),
            (Icons.local_drink_outlined, '${b['bottleCount'] ?? (b['bottles'] as List?)?.length ?? '—'} bottle(s) · ${ml(b['totalVolumeMl'])}'),
          ],
          onTap: () => milkLinkGo(context, '/app/batches/${b['_id']}'),
        ),
      ),
    );
  }
}

// ============================================================ new batch

/// Select cleared bags awaiting pasteurization and pour them, whole, into
/// bottles with a measured fill volume.
class BatchCreateMobile extends StatefulWidget {
  const BatchCreateMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchCreateMobile> createState() => _BatchCreateMobileState();
}

class _BatchCreateMobileState extends State<BatchCreateMobile> {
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
    widget.auth.api.get('/batches/eligible-bags').then((r) {
      if (mounted) setState(() => _available = asMaps(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    }).whenComplete(() {
      if (mounted) setState(() => _loading = false);
    });
  }

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  Set<String> get _used => {for (final b in _bottles) ...b.bags.map((x) => '${x['_id']}')};

  void _pour() {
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
    if (errors.isNotEmpty) return setState(() => _error = errors.join('\n'));
    final total = _bottles.fold<num>(0, (s, b) => s + b.volumeMl);
    final ok = await showConfirmSheet(context,
        title: 'Create batch?', message: '${_bottles.length} bottle(s), ${formatMl(total)}. The bags will move to Processing.', confirm: 'Create');
    if (!ok || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.post('/batches', body: {
        'bottles': [for (final b in _bottles) {'volumeMl': b.volumeMl, 'inventoryIds': b.bags.map((x) => x['_id']).toList()}],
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
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      const Inset(Text('Only bags awaiting pasteurization whose donor screening is Cleared are listed. Each bag goes whole into one bottle '
          '(at most $maxBottleMl mL per bottle, $maxBottles bottles per batch).')),
      if (_error != null) Inset(ErrorBanner(_error!)),
      SectionCard(
        title: 'Bottles (${_bottles.length}/$maxBottles) · ${formatMl(total)}',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_bottles.isEmpty) const Text('Select bags below, then pour them into a bottle.'),
          for (var i = 0; i < _bottles.length; i++)
            Padding(
              key: ObjectKey(_bottles[i]),
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('Bottle ${i + 1}', style: Theme.of(context).textTheme.titleSmall),
                    Text('${_bottles[i].bags.map((x) => x['bagCode']).join(', ')} · bags hold ${formatMl(_bottles[i].poured)}',
                        style: Theme.of(context).textTheme.bodySmall),
                  ]),
                ),
                SizedBox(
                  width: 96,
                  child: TextFormField(
                    initialValue: '${_bottles[i].volumeMl}',
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Fill (mL)', isDense: true),
                    onChanged: (v) => setState(() => _bottles[i].volumeMl = num.tryParse(v.trim()) ?? 0),
                  ),
                ),
                IconButton(tooltip: 'Remove bottle ${i + 1}', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bottles.removeAt(i))),
              ]),
            ),
          TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          FilledButton.icon(
            style: wideButton,
            onPressed: _bottles.isEmpty || _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: Text(_saving ? 'Creating…' : 'Create batch'),
          ),
        ]),
      ),
      SectionCard(
        title: 'Available bags (${free.length})',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          FilledButton.icon(
            style: wideButton,
            onPressed: _selected.isEmpty || _bottles.length >= maxBottles ? null : _pour,
            icon: const Icon(Icons.local_drink),
            label: Text('Pour ${_selected.length} into a bottle (${formatMl(selectedMl)})'),
          ),
          if (_loading) const LinearProgressIndicator(),
          if (!_loading && free.isEmpty) const EmptyState('No more eligible bags.'),
          for (final b in free)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _selected.contains('${b['_id']}'),
              onChanged: (v) => setState(() => v == true ? _selected.add('${b['_id']}') : _selected.remove('${b['_id']}')),
              title: Text('${b['bagCode']} · ${ml(b['currentVolumeMl'])}'),
              subtitle: Text('${mapOf(b['donation'])['donationCode'] ?? ''} · ${b['facility']} / ${b['storageUnit']} · stored ${day(b['storageDate'])}'),
            ),
        ]),
      ),
    ]);
  }
}

// ============================================================ batch detail

/// The next step for a batch at [status], if this user may record it:
/// (label, path, outcomes, field, needsUnit, approval).
(String, String, List<String>, String, bool, bool)? batchNextStep(String status, AppUser u) {
  final past = u.can(['pasteurization.manage']);
  final lab = u.can(['laboratory.manage']);
  return switch (status) {
    'PrePasteurizationTesting' when lab => ('Pre-pasteurization test', 'pre-pasteurization', ['Passed', 'Failed'], 'result', false, false),
    'Pasteurization' when past => ('Pasteurization', 'pasteurization', ['Completed', 'Failed'], 'status', false, false),
    'PostPasteurizationTesting' when lab => ('Post-pasteurization test', 'post-pasteurization', ['Passed', 'Failed'], 'result', false, false),
    'Cooling' when past => ('Cooling', 'cooling', ['Completed', 'Failed'], 'status', true, false),
    'PendingApproval' when u.canDo('batches', 'approve') => ('Final approval', 'approval', ['Approved', 'Rejected'], 'decision', false, true),
    _ => null,
  };
}

class BatchDetailMobile extends StatefulWidget {
  const BatchDetailMobile({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<BatchDetailMobile> createState() => _BatchDetailMobileState();
}

class _BatchDetailMobileState extends State<BatchDetailMobile> {
  bool _busy = false;
  ApiClient get _api => widget.auth.api;
  String get _base => '/batches/${widget.id}';

  Future<void> _run(Future<void> Function() call, String done, Future<void> Function() reload) async {
    setState(() => _busy = true);
    await runAction(context, call, done, reload: reload);
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _deleteDraft() async {
    final ok = await showConfirmSheet(context, title: 'Delete draft?', message: 'The bags return to Awaiting pasteurization.', confirm: 'Delete', destructive: true);
    if (!ok || !mounted) return;
    if (await runAction(context, () => _api.delete(_base), 'Draft deleted.') && mounted) milkLinkGo(context, Modules.batches.path);
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.auth.user!;
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get(_base)).data),
      builder: (context, b, reload) {
        final status = '${b['status']}';
        final p = mapOf(b['processing']);
        final next = batchNextStep(status, u);
        final inventory = asMaps(b['bottleInventory']);
        final draft = status == 'Draft' && u.can(['pasteurization.manage']);

        Widget stage(String title, dynamic rec, String key) {
          final r = mapOf(rec);
          final who = mapOf(r['recordedBy'])['fullName'] ?? mapOf(r['approvedBy'])['fullName'];
          return ListTile(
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

        return [
          if (_busy) const LinearProgressIndicator(),
          StatusCard(
            title: '${b['batchNumber']}',
            status: batchStage(status),
            icon: Icons.science_outlined,
            message: '${b['bottleCount']} bottle(s) · ${ml(b['totalVolumeMl'])} · created ${when(b['createdAt'])}',
          ),
          if (draft) ...[
            Inset(FilledButton.icon(
                style: wideButton,
                onPressed: _busy ? null : () => _run(() => _api.post('$_base/start'), 'Batch started.', reload),
                icon: const Icon(Icons.play_arrow),
                label: const Text('Start processing'))),
            Inset(OutlinedButton(style: wideOutlined, onPressed: _busy ? null : _deleteDraft, child: const Text('Delete draft'))),
          ],
          if (next != null)
            Inset(FilledButton.icon(
              style: wideButton,
              icon: const Icon(Icons.edit_note),
              label: Text('Record: ${next.$1}'),
              onPressed: _busy
                  ? null
                  : () async {
                      final body = await showOpsSheet<Map<String, dynamic>>(
                          context, BatchStepSheet(api: _api, title: next.$1, outcomes: next.$3, field: next.$4, needsUnit: next.$5, approval: next.$6));
                      if (body != null) await _run(() => _api.post('$_base/${next.$2}', body: body), 'Saved.', reload);
                    },
            )),
          if (next == null && !draft && status != 'Approved' && status != 'Rejected')
            const Inset(InfoBanner('Waiting for the next stage by authorized staff.')),
          SectionCard(
            title: 'Stages',
            child: Column(children: [
              stage('Pre-pasteurization test', p['prePasteurization'], 'result'),
              stage('Pasteurization', p['pasteurization'], 'status'),
              stage('Post-pasteurization test', p['postPasteurization'], 'result'),
              stage('Cooling', p['cooling'], 'status'),
              stage('Final approval', p['finalApproval'], 'status'),
            ]),
          ),
          SectionCard(
            title: 'Bottles',
            child: Column(children: [
              for (final bt in asMaps(b['bottles']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.local_drink_outlined),
                  title: Text('Bottle ${bt['bottleNumber']} · ${ml(bt['volumeMl'])}'),
                  subtitle: Text(asMaps(bt['bags']).map((x) => '${x['bagCode']} (${ml(x['volumeMl'])})').join(', ')),
                  trailing: () {
                    final inv = inventory.where((i) => i['bottleNumber'] == bt['bottleNumber']).toList();
                    return inv.isEmpty ? null : StatusBadge('${inv.first['status']}');
                  }(),
                ),
            ]),
          ),
          SectionCard(
            title: 'Details',
            child: FactList([
              ('Donations', asMaps(b['donations']).map((d) => d['donationCode']).join(', ')),
              ('Notes', b['notes']?.toString()),
            ]),
          ),
          SectionCard(
            title: 'History',
            child: ProgressTimeline([
              for (final h in asMaps(b['statusHistory']))
                TimelineStep(
                  '${h['from'] != null ? '${batchStage(h['from'])} to ' : ''}${batchStage(h['to'])}',
                  done: true,
                  at: parseDate(h['at']),
                  note: [if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · '),
                ),
            ]),
          ),
        ];
      },
    );
  }
}

/// Records one batch stage. A failed or rejected result rejects the whole
/// batch; final approval needs the expiration date from the official protocol.
class BatchStepSheet extends StatefulWidget {
  const BatchStepSheet({super.key, required this.api, required this.title, required this.outcomes, required this.field, this.needsUnit = false, this.approval = false});
  final ApiClient api;
  final String title;
  final List<String> outcomes;
  final String field;
  final bool needsUnit;
  final bool approval;

  @override
  State<BatchStepSheet> createState() => _BatchStepSheetState();
}

class _BatchStepSheetState extends State<BatchStepSheet> {
  String? _outcome;
  final _notes = TextEditingController();
  String? _unitId;
  DateTime? _expires;
  final List<LabTestEntry> _tests = [LabTestEntry()];
  final _machine = TextEditingController();
  final _temp = TextEditingController();
  final _hold = TextEditingController();

  bool get _lab => widget.field == 'result';
  bool get _pasteurizer => widget.field == 'status' && !widget.needsUnit;

  String? get _stepError {
    if (_lab) return labStepError(_outcome, _tests);
    if (_pasteurizer) return pasteurizationError(_outcome, machine: _machine.text, temperature: _temp.text, hold: _hold.text);
    return null;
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
    return opsSheet(context, widget.title, [
      const InfoBanner("Record the result decided under the milk bank's official protocol. A failed or rejected result rejects the whole batch."),
      SegmentedButton<String>(
        emptySelectionAllowed: true,
        segments: [for (final o in widget.outcomes) ButtonSegment(value: o, label: Text(o))],
        selected: {if (_outcome != null) _outcome!},
        onSelectionChanged: (s) => setState(() => _outcome = s.isEmpty ? null : s.first),
      ),
      const SizedBox(height: 12),
      if (_lab) ...[
        for (var i = 0; i < _tests.length; i++) ...[
          Row(children: [
            Expanded(child: Text('Test ${i + 1}', style: Theme.of(context).textTheme.titleSmall)),
            if (_tests.length > 1) IconButton(tooltip: 'Remove test', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _tests.removeAt(i))),
          ]),
          TextFormField(
              key: ObjectKey(_tests[i]),
              initialValue: _tests[i].name,
              decoration: const InputDecoration(labelText: 'Test name'),
              onChanged: (v) => setState(() => _tests[i].name = v)),
          DropdownButtonFormField<String>(
            key: ObjectKey(('r', _tests[i])),
            initialValue: _tests[i].result,
            decoration: const InputDecoration(labelText: 'Result'),
            items: const [DropdownMenuItem(value: 'Passed', child: Text('Passed')), DropdownMenuItem(value: 'Failed', child: Text('Failed'))],
            onChanged: (v) => setState(() => _tests[i].result = v),
          ),
          TextFormField(
              key: ObjectKey(('f', _tests[i])),
              initialValue: _tests[i].reference,
              decoration: const InputDecoration(labelText: 'Lab reference (optional)'),
              onChanged: (v) => _tests[i].reference = v),
          const SizedBox(height: 8),
        ],
        TextButton.icon(
            icon: const Icon(Icons.add),
            label: const Text('Add test'),
            onPressed: _tests.length >= 20 ? null : () => setState(() => _tests.add(LabTestEntry()))),
      ],
      if (_pasteurizer && _positive) ...[
        TextField(controller: _machine, decoration: const InputDecoration(labelText: 'Pasteurizer / machine'), onChanged: (_) => setState(() {})),
        TextField(
            controller: _temp,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Recorded temperature (°C)'),
            onChanged: (_) => setState(() {})),
        TextField(
            controller: _hold,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Holding time (minutes)'),
            onChanged: (_) => setState(() {})),
        const SizedBox(height: 8),
      ],
      if (_outcome != null && _stepError != null)
        Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_stepError!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
      if (widget.needsUnit && _positive)
        StorageUnitField(
            api: widget.api, value: _unitId, purpose: 'PasteurizedStorage', label: 'Freezer for the cooled bottles', onChanged: (v) => setState(() => _unitId = v)),
      if (widget.approval && _positive)
        OutlinedButton.icon(
          style: wideOutlined,
          icon: const Icon(Icons.event),
          label: Text(_expires == null ? 'Expiration date (from the official protocol)' : 'Expires ${formatDate(_expires)}'),
          onPressed: () async {
            final now = DateTime.now();
            final d = await showDatePicker(
                context: context, initialDate: now.add(const Duration(days: 1)), firstDate: now.add(const Duration(days: 1)), lastDate: now.add(const Duration(days: 730)));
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
      FilledButton(
        style: wideButton,
        onPressed: _valid
            ? () => Navigator.pop(context, <String, dynamic>{
                  widget.field: _outcome,
                  if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                  if (widget.needsUnit && _positive) 'storageUnitId': _unitId,
                  if (_lab) 'tests': [for (final t in _tests) t.toJson()],
                  if (_pasteurizer && _positive) ...{
                    'machine': _machine.text.trim(),
                    'temperatureC': double.parse(_temp.text.trim()),
                    'holdMinutes': double.parse(_hold.text.trim()),
                  },
                  if (widget.approval && _positive) 'expirationDate': DateTime(_expires!.year, _expires!.month, _expires!.day, 23, 59).toUtc().toIso8601String(),
                })
            : null,
        child: const Text('Save'),
      ),
    ]);
  }
}
