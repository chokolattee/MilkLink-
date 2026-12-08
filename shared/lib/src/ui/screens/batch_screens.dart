import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

const maxBottles = 46;
const maxBottleMl = 250;

const batchStatusLabels = {
  'Draft': 'Draft',
  'PrePasteurizationTesting': 'Pre-pasteurization testing',
  'Pasteurization': 'Pasteurization',
  'PostPasteurizationTesting': 'Post-pasteurization testing',
  'Cooling': 'Cooling',
  'PendingApproval': 'Pending approval',
  'Approved': 'Approved',
  'Rejected': 'Rejected',
};

/// A bottle being planned: whole bags poured in, measured fill volume.
class PlannedBottle {
  PlannedBottle(this.bags, this.volumeMl);
  final List<Map<String, dynamic>> bags;
  num volumeMl;

  num get poured => bags.fold<num>(0, (s, b) => s + ((b['currentVolumeMl'] as num?) ?? 0));
}

/// Client-side copy of backend utils/batchRules.js bottlePlanErrors. The backend re-checks.
List<String> plannedBottleErrors(List<PlannedBottle> bottles) {
  final errors = <String>[];
  if (bottles.isEmpty) errors.add('Add at least one bottle');
  if (bottles.length > maxBottles) errors.add('A batch holds at most $maxBottles bottles');
  for (var i = 0; i < bottles.length; i++) {
    final b = bottles[i];
    if (b.volumeMl <= 0) errors.add('Bottle ${i + 1}: volume must be greater than 0');
    if (b.volumeMl > maxBottleMl) errors.add('Bottle ${i + 1}: at most $maxBottleMl mL');
    if (b.volumeMl > b.poured) errors.add('Bottle ${i + 1}: volume is more than its bags hold');
  }
  return errors;
}

/// Pasteurization batches list.
class BatchesScreen extends StatefulWidget {
  const BatchesScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchesScreen> createState() => _BatchesScreenState();
}

class _BatchesScreenState extends State<BatchesScreen> {
  List<Map<String, dynamic>> _items = [];
  String? _status;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/batches', query: {'limit': '100', 'status': _status});
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final canCreate = widget.auth.user!.can(['pasteurization.manage']);
    return Scaffold(
      floatingActionButton: canCreate
          ? FloatingActionButton.extended(onPressed: () => context.go('/app/batches/new'), icon: const Icon(Icons.add), label: const Text('New batch'))
          : null,
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Pasteurization batches', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          SizedBox(
            width: 280,
            child: DropdownButtonFormField<String?>(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                const DropdownMenuItem(value: null, child: Text('All')),
                ...batchStatusLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))),
              ],
              onChanged: (v) {
                _status = v;
                _load();
              },
            ),
          ),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ErrorBanner(_error!),
          if (!_loading && _items.isEmpty) const EmptyState('No batches yet.', icon: Icons.science_outlined),
          ..._items.map((b) => Card(
                child: ListTile(
                  title: Text('${b['batchNumber']}'),
                  subtitle: Text('${b['bottleCount']} bottle(s) · ${formatMl(b['totalVolumeMl'])} · ${formatDate(parseDate(b['createdAt']))}'),
                  trailing: StatusBadge(batchStatusLabels['${b['status']}'] ?? '${b['status']}'),
                  onTap: () => context.go('/app/batches/${b['_id']}'),
                ),
              )),
          const SizedBox(height: 72),
        ]),
      ),
    );
  }
}

/// Builds a batch: pick cleared bags awaiting pasteurization and group them into bottles.
class BatchCreateScreen extends StatefulWidget {
  const BatchCreateScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchCreateScreen> createState() => _BatchCreateScreenState();
}

class _BatchCreateScreenState extends State<BatchCreateScreen> {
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
      setState(() => _available = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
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
        'bottles': _bottles.map((b) => {'volumeMl': b.volumeMl, 'inventoryIds': b.bags.map((x) => x['_id']).toList()}).toList(),
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      });
      if (mounted) context.go('/app/batches/${(r.data as Map)['_id']}');
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final used = _used;
    final free = _available.where((b) => !used.contains('${b['_id']}')).toList();
    final selectedMl = free.where((b) => _selected.contains('${b['_id']}')).fold<num>(0, (s, b) => s + ((b['currentVolumeMl'] as num?) ?? 0));
    return SingleChildScrollView(
      child: ResponsiveCenter(
        maxWidth: 900,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('New batch', style: Theme.of(context).textTheme.headlineMedium),
          const InfoBanner('Only bags awaiting pasteurization whose donor screening is Cleared are listed. Each bag goes whole into one bottle. '
              'Enter the measured fill volume of each bottle (at most $maxBottleMl mL, at most $maxBottles bottles).'),
          if (_error != null) ErrorBanner(_error!),
          if (_loading) const LinearProgressIndicator(),
          Text('Bottles (${_bottles.length}/$maxBottles)', style: Theme.of(context).textTheme.titleLarge),
          ..._bottles.asMap().entries.map((e) {
            final b = e.value;
            return Card(
              child: ListTile(
                title: Text('Bottle ${e.key + 1}: ${b.bags.map((x) => x['bagCode']).join(', ')}'),
                subtitle: Text('Bags hold ${formatMl(b.poured)}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  SizedBox(
                    width: 110,
                    child: TextFormField(
                      initialValue: '${b.volumeMl}',
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(labelText: 'Fill (mL)'),
                      onChanged: (v) => b.volumeMl = num.tryParse(v.trim()) ?? 0,
                    ),
                  ),
                  IconButton(tooltip: 'Remove bottle', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bottles.removeAt(e.key))),
                ]),
              ),
            );
          }),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('Available bags (${free.length})', style: Theme.of(context).textTheme.titleLarge)),
            ElevatedButton.icon(
              onPressed: _selected.isEmpty || _bottles.length >= maxBottles ? null : _addBottle,
              icon: const Icon(Icons.local_drink),
              label: Text('Pour ${_selected.length} bag(s) into a bottle (${formatMl(selectedMl)})'),
            ),
          ]),
          if (!_loading && free.isEmpty) const EmptyState('No more eligible bags.'),
          ...free.map((b) {
            final id = '${b['_id']}';
            final donation = b['donation'] is Map ? b['donation'] as Map : const {};
            return CheckboxListTile(
              dense: true,
              value: _selected.contains(id),
              onChanged: (v) => setState(() => v == true ? _selected.add(id) : _selected.remove(id)),
              title: Text('${b['bagCode']} · ${formatMl(b['currentVolumeMl'])}'),
              subtitle: Text('${donation['donationCode'] ?? ''} · ${b['facility']} / ${b['storageUnit']} · stored ${formatDate(parseDate(b['storageDate']))}'),
            );
          }),
          const SizedBox(height: 12),
          TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          PrimaryButton(label: 'Create batch', loading: _saving, onPressed: _bottles.isEmpty ? null : _save),
        ]),
      ),
    );
  }
}

/// One batch with its stage records and the next action for the user's permission.
class BatchDetailScreen extends StatefulWidget {
  const BatchDetailScreen({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<BatchDetailScreen> createState() => _BatchDetailScreenState();
}

class _BatchDetailScreenState extends State<BatchDetailScreen> {
  Map<String, dynamic>? _b;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.auth.api.get('/batches/${widget.id}');
      setState(() {
        _b = Map<String, dynamic>.from(r.data as Map);
        _error = null;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  Future<void> _call(Future<ApiResult> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _step(String path, String title, List<String> outcomes, String field, {bool needsUnit = false, bool approval = false}) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _StepDialog(api: widget.auth.api, title: title, outcomes: outcomes, field: field, needsUnit: needsUnit, approval: approval),
    );
    if (body == null) return;
    await _call(() => widget.auth.api.post('/batches/${widget.id}/$path', body: body), 'Saved.');
  }

  Widget _actions(String status) {
    final u = widget.auth.user!;
    final past = u.can(['pasteurization.manage']);
    final lab = u.can(['laboratory.manage']);
    final buttons = <Widget>[
      if (status == 'Draft' && past) ...[
        ElevatedButton(
          onPressed: () => _call(() => widget.auth.api.post('/batches/${widget.id}/start'), 'Batch started.'),
          child: const Text('Start processing'),
        ),
        OutlinedButton(
          onPressed: () async {
            final ok = await confirmDialog(context, title: 'Delete draft?', message: 'The bags return to Awaiting pasteurization.', confirm: 'Delete');
            if (!ok) return;
            try {
              await widget.auth.api.delete('/batches/${widget.id}');
              if (mounted) context.go('/app/batches');
            } catch (e) {
              if (mounted) showSnack(context, errorText(e));
            }
          },
          child: const Text('Delete draft'),
        ),
      ],
      if (status == 'PrePasteurizationTesting' && lab)
        ElevatedButton(onPressed: () => _step('pre-pasteurization', 'Pre-pasteurization test', ['Passed', 'Failed'], 'result'), child: const Text('Record pre-pasteurization test')),
      if (status == 'Pasteurization' && past)
        ElevatedButton(onPressed: () => _step('pasteurization', 'Pasteurization', ['Completed', 'Failed'], 'status'), child: const Text('Record pasteurization')),
      if (status == 'PostPasteurizationTesting' && lab)
        ElevatedButton(onPressed: () => _step('post-pasteurization', 'Post-pasteurization test', ['Passed', 'Failed'], 'result'), child: const Text('Record post-pasteurization test')),
      if (status == 'Cooling' && past)
        ElevatedButton(onPressed: () => _step('cooling', 'Cooling', ['Completed', 'Failed'], 'status', needsUnit: true), child: const Text('Record cooling')),
      if (status == 'PendingApproval' && u.isAdmin)
        ElevatedButton(onPressed: () => _step('approval', 'Final approval', ['Approved', 'Rejected'], 'decision', approval: true), child: const Text('Final approval')),
    ];
    if (buttons.isEmpty) {
      if (status == 'Approved' || status == 'Rejected') return const SizedBox.shrink();
      return const InfoBanner('Waiting for the next stage by authorized staff.');
    }
    return Wrap(spacing: 8, runSpacing: 8, children: buttons);
  }

  @override
  Widget build(BuildContext context) {
    final b = _b;
    if (b == null) return Center(child: _error != null ? ErrorBanner(_error!) : const CircularProgressIndicator());
    final p = b['processing'] is Map ? b['processing'] as Map : const {};

    Widget stage(String title, dynamic rec, String key) {
      final r = rec is Map ? rec : const {};
      final who = r['recordedBy'] is Map ? r['recordedBy']['fullName'] : (r['approvedBy'] is Map ? r['approvedBy']['fullName'] : null);
      final value = r[key] ?? 'Pending';
      return ListTile(
        dense: true,
        title: Text(title),
        subtitle: Text([
          if (r['date'] != null || r['approvedAt'] != null) formatDateTime(parseDate(r['date'] ?? r['approvedAt'])),
          if (who != null) '$who',
          if (r['notes'] != null) '${r['notes']}',
        ].join(' · ')),
        trailing: StatusBadge('$value'),
      );
    }

    return SingleChildScrollView(
      child: ResponsiveCenter(
        maxWidth: 900,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconButton(tooltip: 'Back', icon: const Icon(Icons.arrow_back), onPressed: () => context.go('/app/batches')),
            Expanded(child: Text('${b['batchNumber']}', style: Theme.of(context).textTheme.headlineMedium)),
            StatusBadge(batchStatusLabels['${b['status']}'] ?? '${b['status']}'),
          ]),
          Text('${b['bottleCount']} bottle(s) · ${formatMl(b['totalVolumeMl'])} · donations: ${asMaps(b['donations']).map((d) => d['donationCode']).join(', ')}'),
          if (b['notes'] != null) Text('Notes: ${b['notes']}'),
          const SizedBox(height: 12),
          if (_busy) const LinearProgressIndicator(),
          _actions('${b['status']}'),
          const SizedBox(height: 12),
          Text('Stages', style: Theme.of(context).textTheme.titleLarge),
          stage('Pre-pasteurization test', p['prePasteurization'], 'result'),
          stage('Pasteurization', p['pasteurization'], 'status'),
          stage('Post-pasteurization test', p['postPasteurization'], 'result'),
          stage('Cooling', p['cooling'], 'status'),
          stage('Final approval', p['finalApproval'], 'status'),
          const SizedBox(height: 12),
          Text('Bottles', style: Theme.of(context).textTheme.titleLarge),
          ...asMaps(b['bottles']).map((bt) {
            final inv = asMaps(b['bottleInventory']).where((i) => i['bottleNumber'] == bt['bottleNumber']).toList();
            return ListTile(
              dense: true,
              title: Text('Bottle ${bt['bottleNumber']} · ${formatMl(bt['volumeMl'])}'),
              subtitle: Text(asMaps(bt['bags']).map((x) => '${x['bagCode']} (${formatMl(x['volumeMl'])})').join(', ')),
              trailing: inv.isEmpty ? null : StatusBadge('${inv.first['status']}'),
            );
          }),
          const SizedBox(height: 12),
          Text('History', style: Theme.of(context).textTheme.titleLarge),
          ...asMaps(b['statusHistory']).map((h) => ListTile(
                dense: true,
                title: Text('${batchStatusLabels[h['from']] ?? h['from'] ?? ''} → ${batchStatusLabels[h['to']] ?? h['to']}'),
                subtitle: Text([formatDateTime(parseDate(h['at'])), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · ')),
              )),
        ]),
      ),
    );
  }
}

class _StepDialog extends StatefulWidget {
  const _StepDialog({required this.api, required this.title, required this.outcomes, required this.field, this.needsUnit = false, this.approval = false});
  final ApiClient api;
  final String title;
  final List<String> outcomes;
  final String field;
  final bool needsUnit;
  final bool approval;

  @override
  State<_StepDialog> createState() => _StepDialogState();
}

class _StepDialogState extends State<_StepDialog> {
  String? _outcome;
  final _notes = TextEditingController();
  List<Map<String, dynamic>> _units = [];
  String? _unitId;
  DateTime? _expires;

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
    super.dispose();
  }

  bool get _positive => _outcome == widget.outcomes.first;

  bool get _valid {
    if (_outcome == null) return false;
    if (widget.needsUnit && _positive && _unitId == null) return false;
    if (widget.approval && _positive && _expires == null) return false;
    if (widget.approval && !_positive && _notes.text.trim().isEmpty) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final units = [..._units]..sort((a, b) => (a['purpose'] == 'PasteurizedStorage' ? 0 : 1).compareTo(b['purpose'] == 'PasteurizedStorage' ? 0 : 1));
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const InfoBanner('Record the result decided under the milk bank\'s official protocol. A failed or rejected result rejects the whole batch.'),
            SegmentedButton<String>(
              emptySelectionAllowed: true,
              segments: widget.outcomes.map((o) => ButtonSegment(value: o, label: Text(o))).toList(),
              selected: {if (_outcome != null) _outcome!},
              onSelectionChanged: (s) => setState(() => _outcome = s.isEmpty ? null : s.first),
            ),
            if (widget.needsUnit && _positive)
              DropdownButtonFormField<String>(
                initialValue: _unitId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Freezer for the cooled bottles'),
                items: units.map((u) => DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} · ${u['name']} (${u['purpose']})'))).toList(),
                onChanged: (v) => setState(() => _unitId = v),
              ),
            if (widget.approval && _positive)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.event),
                title: Text(_expires == null ? 'Expiration date (from the official protocol)' : 'Expires ${formatDate(_expires)}'),
                onTap: () async {
                  final now = DateTime.now();
                  final d = await showDatePicker(context: context, initialDate: now.add(const Duration(days: 1)), firstDate: now.add(const Duration(days: 1)), lastDate: now.add(const Duration(days: 730)));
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
        ElevatedButton(
          onPressed: _valid
              ? () => Navigator.pop(context, {
                    widget.field: _outcome,
                    if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                    if (widget.needsUnit && _positive) 'storageUnitId': _unitId,
                    if (widget.approval && _positive) 'expirationDate': DateTime(_expires!.year, _expires!.month, _expires!.day, 23, 59).toUtc().toIso8601String(),
                  })
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
