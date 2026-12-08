import 'package:flutter/material.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

const storageStatusLabels = {
  'PendingScreening': 'Pending screening',
  'Quarantine': 'Quarantine',
  'AwaitingPasteurization': 'Awaiting pasteurization',
  'Processing': 'Processing',
  'PendingApproval': 'Pending approval',
  'Released': 'Released',
  'Expired': 'Expired',
  'Disposed': 'Disposed',
};

/// Same rules as backend utils/transferRules.js. The backend re-checks them.
const storageTransitions = <String, List<String>>{
  'PendingScreening': ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Disposed'],
  'Quarantine': ['Quarantine', 'AwaitingPasteurization', 'Disposed'],
  'AwaitingPasteurization': ['AwaitingPasteurization', 'Quarantine', 'Disposed'],
  'PendingApproval': ['PendingApproval'],
  'Released': ['Released', 'Quarantine', 'Disposed'],
  'Expired': ['Disposed'],
};

/// Target statuses allowed for every selected item.
List<String> commonTargets(Iterable<String> fromStatuses) {
  final sets = fromStatuses.map((s) => (storageTransitions[s] ?? const <String>[]).toSet()).toList();
  if (sets.isEmpty) return const [];
  return sets.reduce((a, b) => a.intersection(b)).toList();
}

/// Staff: raw milk inventory with two-step storage transfers.
class StorageScreen extends StatefulWidget {
  const StorageScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StorageScreen> createState() => _StorageScreenState();
}

class _StorageScreenState extends State<StorageScreen> {
  List<Map<String, dynamic>> _items = [];
  List<Map<String, dynamic>> _summary = [];
  final Set<String> _selected = {};
  String? _status = 'PendingScreening';
  String? _unitType;
  bool _pendingOnly = false;
  final _q = TextEditingController();
  bool _loading = true;
  String? _error;

  bool get _canMove => widget.auth.user!.can(['storage.manage']);

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
      _selected.clear();
    });
    try {
      final r = await widget.auth.api.get('/inventory', query: {
        'limit': '100',
        'status': _pendingOnly ? null : _status,
        'unitType': _unitType,
        if (_pendingOnly) 'pendingTransfer': 'true',
        if (_q.text.trim().isNotEmpty) 'q': _q.text.trim(),
      });
      List<Map<String, dynamic>> summary = _summary;
      try {
        summary = asMaps((await widget.auth.api.get('/inventory/summary')).data);
      } catch (_) {
        // Summary needs storage, inventory or laboratory permission; the list still works.
      }
      setState(() {
        _items = asMaps(r.data);
        _summary = summary;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _chosen => _items.where((i) => _selected.contains('${i['_id']}')).toList();

  Future<void> _post(String path, Map<String, dynamic> body, String done) async {
    try {
      await widget.auth.api.post(path, body: body);
      if (mounted) showSnack(context, done);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _startTransfer() async {
    final chosen = _chosen;
    if (chosen.any((i) => i['pendingTransfer'] != null)) {
      showSnack(context, 'Some selected items already have a pending transfer.');
      return;
    }
    final targets = commonTargets(chosen.map((i) => '${i['status']}'));
    if (targets.isEmpty) {
      showSnack(context, 'The selected items cannot be moved together.');
      return;
    }
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _TransferDialog(api: widget.auth.api, targets: targets, count: chosen.length),
    );
    if (body == null) return;
    await _post('/inventory/transfers', {...body, 'inventoryIds': _selected.toList()}, 'Transfer started. The receiving side must confirm it.');
  }

  Future<void> _expire() async {
    try {
      final r = await widget.auth.api.post('/inventory/expire');
      if (mounted) showSnack(context, '${(r.data as Map)['expired']} bottle(s) marked Expired.');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _confirm() async {
    final ok = await confirmDialog(context,
        title: 'Confirm receipt?',
        message: 'Confirm that you received ${_selected.length} item(s) at the destination.',
        confirm: 'Confirm receipt');
    if (ok) await _post('/inventory/transfers/confirm', {'inventoryIds': _selected.toList()}, 'Transfer confirmed.');
  }

  Future<void> _cancel() async {
    final reason = await askReason(context, title: 'Cancel transfer', label: 'Remarks', confirm: 'Cancel transfer');
    if (reason != null) await _post('/inventory/transfers/cancel', {'inventoryIds': _selected.toList(), 'remarks': reason}, 'Transfer cancelled.');
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    final allPending = chosen.isNotEmpty && chosen.every((i) => i['pendingTransfer'] != null);
    final nonePending = chosen.isNotEmpty && chosen.every((i) => i['pendingTransfer'] == null);
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Milk storage', style: Theme.of(context).textTheme.headlineMedium),
        const SizedBox(height: 8),
        if (_summary.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _summary
                .map((s) => Chip(label: Text('${storageStatusLabels[s['_id']] ?? s['_id']}: ${s['count']} · ${formatMl(s['volumeMl'])}')))
                .toList(),
          ),
        const SizedBox(height: 8),
        Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 240,
            child: DropdownButtonFormField<String?>(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'Status'),
              items: [
                const DropdownMenuItem(value: null, child: Text('All')),
                ...storageStatusLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))),
              ],
              onChanged: (v) {
                _status = v;
                _load();
              },
            ),
          ),
          SizedBox(
            width: 220,
            child: TextField(
              controller: _q,
              decoration: InputDecoration(labelText: 'Bag or inventory code', suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _load)),
              onSubmitted: (_) => _load(),
            ),
          ),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: 'Bag', label: Text('Raw bags')),
              ButtonSegment(value: 'Bottle', label: Text('Pasteurized bottles')),
            ],
            selected: {if (_unitType != null) _unitType!},
            onSelectionChanged: (s) {
              _unitType = s.isEmpty ? null : s.first;
              _load();
            },
          ),
          if (widget.auth.user!.can(['inventory.manage', 'storage.manage']))
            OutlinedButton.icon(onPressed: _expire, icon: const Icon(Icons.event_busy), label: const Text('Mark expired bottles')),
          FilterChip(
            label: const Text('Pending transfers'),
            selected: _pendingOnly,
            onSelected: (v) {
              _pendingOnly = v;
              _load();
            },
          ),
        ]),
        if (_canMove && _selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${_selected.length} selected'),
              if (nonePending) ElevatedButton.icon(onPressed: _startTransfer, icon: const Icon(Icons.move_up), label: const Text('Start transfer')),
              if (allPending) ElevatedButton.icon(onPressed: _confirm, icon: const Icon(Icons.check), label: const Text('Confirm receipt')),
              if (allPending) OutlinedButton(onPressed: _cancel, child: const Text('Cancel transfer')),
              TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear')),
            ]),
          ),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ErrorBanner(_error!),
        if (!_loading && _items.isEmpty) const EmptyState('No inventory records.', icon: Icons.kitchen_outlined),
        ..._items.map((i) {
          final id = '${i['_id']}';
          final p = i['pendingTransfer'] is Map ? i['pendingTransfer'] as Map : null;
          final donation = i['donation'] is Map ? i['donation'] as Map : const {};
          return Card(
            child: CheckboxListTile(
              value: _selected.contains(id),
              onChanged: _canMove && i['status'] != 'Disposed'
                  ? (v) => setState(() => v == true ? _selected.add(id) : _selected.remove(id))
                  : null,
              title: Text('${i['bagCode'] ?? i['inventoryCode']} · ${formatMl(i['currentVolumeMl'])}'),
              subtitle: Text([
                '${i['facility']} / ${i['storageUnit'] ?? '-'} · stored ${formatDate(parseDate(i['storageDate']))}',
                'Donation ${donation['donationCode'] ?? '-'} · screening ${donation['screeningStatus'] ?? '-'}',
                if (p != null) 'Pending: to ${p['toStorageUnit'] ?? '(disposal)'} as ${storageStatusLabels[p['toStatus']] ?? p['toStatus']}',
              ].join('\n')),
              isThreeLine: true,
              secondary: StatusBadge(storageStatusLabels['${i['status']}'] ?? '${i['status']}'),
            ),
          );
        }),
      ]),
    );
  }
}

class _TransferDialog extends StatefulWidget {
  const _TransferDialog({required this.api, required this.targets, required this.count});
  final ApiClient api;
  final List<String> targets;
  final int count;

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  List<Map<String, dynamic>> _units = [];
  String? _toStatus;
  String? _unitId;
  final _remarks = TextEditingController();
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.get('/storage-units').then((r) {
      if (mounted) setState(() => _units = asMaps(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  bool get _disposal => _toStatus == 'Disposed';
  bool get _valid => _toStatus != null && (_disposal ? _remarks.text.trim().isNotEmpty : _unitId != null);

  @override
  Widget build(BuildContext context) {
    // Units whose purpose matches the target status are listed first.
    final units = [..._units]..sort((a, b) => (a['purpose'] == _toStatus ? 0 : 1).compareTo(b['purpose'] == _toStatus ? 0 : 1));
    return AlertDialog(
      scrollable: true,
      title: Text('Transfer ${widget.count} item(s)'),
      content: SizedBox(
        width: 440,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          if (_error != null) ErrorBanner(_error!),
          DropdownButtonFormField<String>(
            initialValue: _toStatus,
            decoration: const InputDecoration(labelText: 'New status'),
            items: widget.targets.map((t) => DropdownMenuItem(value: t, child: Text(storageStatusLabels[t] ?? t))).toList(),
            onChanged: (v) => setState(() => _toStatus = v),
          ),
          if (_toStatus == 'AwaitingPasteurization')
            const InfoBanner('Only milk from donors whose screening is Cleared can be moved here.'),
          if (!_disposal)
            DropdownButtonFormField<String>(
              initialValue: _unitId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Destination storage unit'),
              items: units
                  .map((u) => DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} · ${u['name']} (${u['facility']}, ${u['purpose']})')))
                  .toList(),
              onChanged: (v) => setState(() => _unitId = v),
            ),
          TextField(
            controller: _remarks,
            maxLength: 1000,
            maxLines: 2,
            decoration: InputDecoration(labelText: _disposal ? 'Reason for disposal (required)' : 'Remarks (optional)'),
            onChanged: (_) => setState(() {}),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _valid
              ? () => Navigator.pop(context, {
                    'toStatus': _toStatus,
                    if (!_disposal) 'toStorageUnitId': _unitId,
                    if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
                  })
              : null,
          child: const Text('Start transfer'),
        ),
      ],
    );
  }
}

const storageUnitPurposes = ['PendingScreening', 'Quarantine', 'AwaitingPasteurization', 'Processing', 'PasteurizedStorage', 'General'];

/// Admin: freezers and refrigerators.
class StorageUnitsScreen extends StatefulWidget {
  const StorageUnitsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StorageUnitsScreen> createState() => _StorageUnitsScreenState();
}

class _StorageUnitsScreenState extends State<StorageUnitsScreen> {
  List<Map<String, dynamic>> _units = [];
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
      final r = await widget.auth.api.get('/storage-units', query: {'active': 'all'});
      setState(() => _units = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit([Map<String, dynamic>? unit]) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _UnitDialog(unit: unit));
    if (body == null) return;
    try {
      if (unit == null) {
        await widget.auth.api.post('/storage-units', body: body);
      } else {
        await widget.auth.api.patch('/storage-units/${unit['_id']}', body: body);
      }
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Add unit')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Storage units', style: Theme.of(context).textTheme.headlineMedium),
          const InfoBanner('Storage temperatures follow the official milk bank protocol. MilkLink does not set them.'),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ErrorBanner(_error!),
          if (!_loading && _units.isEmpty) const EmptyState('No storage units yet. Add the milk bank\'s freezers and refrigerators.'),
          ..._units.map((u) => Card(
                child: ListTile(
                  leading: Icon(u['type'] == 'Freezer' ? Icons.ac_unit : Icons.kitchen),
                  title: Text('${u['code']} · ${u['name']}'),
                  subtitle: Text('${u['facility']} · ${u['type']} · ${u['purpose']}'),
                  trailing: StatusBadge(u['active'] == true ? 'Active' : 'Deactivated'),
                  onTap: () => _edit(u),
                ),
              )),
          const SizedBox(height: 72),
        ]),
      ),
    );
  }
}

class _UnitDialog extends StatefulWidget {
  const _UnitDialog({this.unit});
  final Map<String, dynamic>? unit;

  @override
  State<_UnitDialog> createState() => _UnitDialogState();
}

class _UnitDialogState extends State<_UnitDialog> {
  final _form = GlobalKey<FormState>();
  late final _code = TextEditingController(text: widget.unit?['code']?.toString());
  late final _name = TextEditingController(text: widget.unit?['name']?.toString());
  late final _facility = TextEditingController(text: widget.unit?['facility']?.toString());
  late final _notes = TextEditingController(text: widget.unit?['notes']?.toString());
  late String _type = widget.unit?['type']?.toString() ?? 'Freezer';
  late String _purpose = widget.unit?['purpose']?.toString() ?? 'General';
  late bool _active = widget.unit?['active'] != false;

  @override
  void dispose() {
    for (final c in [_code, _name, _facility, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.unit != null;
    return AlertDialog(
      title: Text(editing ? 'Edit storage unit' : 'Add storage unit'),
      content: SizedBox(
        width: 420,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              TextFormField(
                controller: _code,
                enabled: !editing,
                decoration: const InputDecoration(labelText: 'Code (e.g. FRZ-01)'),
                validator: (v) => RegExp(r'^[A-Za-z0-9-]{2,30}$').hasMatch((v ?? '').trim()) ? null : '2-30 letters, numbers or dashes',
              ),
              TextFormField(controller: _name, maxLength: 100, decoration: const InputDecoration(labelText: 'Name'), validator: (v) => Validators.required(v, 'Name')),
              TextFormField(controller: _facility, maxLength: 100, decoration: const InputDecoration(labelText: 'Facility'), validator: (v) => Validators.required(v, 'Facility')),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: const ['Freezer', 'Refrigerator'].map((t) => DropdownMenuItem(value: t, child: Text(t))).toList(),
                onChanged: (v) => _type = v ?? _type,
              ),
              DropdownButtonFormField<String>(
                initialValue: _purpose,
                decoration: const InputDecoration(labelText: 'Intended content'),
                items: storageUnitPurposes.map((p) => DropdownMenuItem(value: p, child: Text(p))).toList(),
                onChanged: (v) => _purpose = v ?? _purpose,
              ),
              TextFormField(controller: _notes, maxLength: 500, decoration: const InputDecoration(labelText: 'Notes (optional)')),
              if (editing) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, {
              if (!editing) 'code': _code.text.trim().toUpperCase(),
              'name': _name.text.trim(),
              'facility': _facility.text.trim(),
              'type': _type,
              'purpose': _purpose,
              if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
              if (editing) 'active': _active,
            });
          },
          child: const Text('Save'),
        ),
      ],
    );
  }
}
