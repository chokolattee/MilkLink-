import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

String _storageLabel(dynamic s) => storageStatusLabels['$s'] ?? '$s';

/// Inventory and storage: totals by status, a filterable table, and bulk
/// two-step transfers (start here, confirm on the Transfers page or here).
class StoragePage extends StatefulWidget {
  const StoragePage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StoragePage> createState() => _StoragePageState();
}

class _StoragePageState extends State<StoragePage> {
  late final PagedQuery _q = PagedQuery(
    api: widget.auth.api,
    path: '/inventory',
    sortKey: 'storageDate',
    filters: {'status': 'PendingScreening'},
  )..load();
  List<Map<String, dynamic>> _summary = [];

  ApiClient get _api => widget.auth.api;
  bool get _canMove => widget.auth.user!.can(['storage.manage']);

  @override
  void initState() {
    super.initState();
    _loadSummary();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _loadSummary() async {
    try {
      final s = asMaps((await _api.get('/inventory/summary')).data);
      if (mounted) setState(() => _summary = s);
    } catch (_) {
      // The summary needs storage, inventory or laboratory permission; the table still works.
    }
  }

  Future<void> _post(String path, Map<String, dynamic> body, String done) async {
    try {
      await _api.post(path, body: body);
      if (mounted) showSnack(context, done);
      await _loadSummary();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  List<String> _ids(List<RecordRow> rows) => [for (final r in rows) '${r['_id']}'];

  Future<void> _startTransfer(List<RecordRow> rows) async {
    if (rows.any((i) => i['status'] == 'Disposed')) {
      showSnack(context, 'Disposed items cannot be moved.');
      return;
    }
    if (rows.any((i) => i['pendingTransfer'] != null)) {
      showSnack(context, 'Some selected items already have a pending transfer.');
      return;
    }
    final targets = commonTargets(rows.map((i) => '${i['status']}'));
    if (targets.isEmpty) {
      showSnack(context, 'The selected items cannot be moved together.');
      return;
    }
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _TransferDialog(api: _api, targets: targets, count: rows.length),
    );
    if (body == null) return;
    await _post('/inventory/transfers', {...body, 'inventoryIds': _ids(rows)}, 'Transfer started. The receiving side must confirm it.');
  }

  Future<void> _confirm(List<RecordRow> rows) async {
    if (rows.any((i) => i['pendingTransfer'] == null)) {
      showSnack(context, 'Select only items with a pending transfer.');
      return;
    }
    final ok = await confirmDialog(context,
        title: 'Confirm receipt?', message: 'Confirm that you received ${rows.length} item(s) at the destination.', confirm: 'Confirm receipt');
    if (ok) await _post('/inventory/transfers/confirm', {'inventoryIds': _ids(rows)}, 'Transfer confirmed.');
  }

  Future<void> _cancel(List<RecordRow> rows) async {
    if (rows.any((i) => i['pendingTransfer'] == null)) {
      showSnack(context, 'Select only items with a pending transfer.');
      return;
    }
    final remarks = await showDecisionDialog(context,
        title: 'Cancel transfer', message: '${rows.length} item(s) selected.', confirm: 'Cancel transfer', requireReason: true, reasonLabel: 'Remarks', destructive: true);
    if (remarks != null) await _post('/inventory/transfers/cancel', {'inventoryIds': _ids(rows), 'remarks': remarks}, 'Transfer cancelled.');
  }

  Future<void> _expire() async {
    try {
      final r = await _api.post('/inventory/expire');
      if (mounted) showSnack(context, '${mapOf(r.data)['expired']} bottle(s) marked Expired.');
      await _q.load();
      await _loadSummary();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Inventory and Storage',
      subtitle: 'Raw bags and pasteurized bottles by storage status. Select rows to start, confirm or cancel a transfer.',
      actions: [
        if (widget.auth.user!.can(['inventory.manage', 'storage.manage']))
          OutlinedButton.icon(onPressed: _expire, icon: const Icon(Icons.event_busy), label: const Text('Mark expired bottles')),
        OutlinedButton.icon(onPressed: () => milkLinkGo(context, Modules.transfers.path), icon: const Icon(Icons.move_down), label: const Text('Pending transfers')),
      ],
      children: [
        if (_summary.isNotEmpty) ...[
          KpiGrid(minCardWidth: 200, cards: [
            for (final s in _summary)
              KpiCard(
                label: _storageLabel(s['_id']),
                value: '${s['count']}',
                caption: ml(s['volumeMl']),
                icon: Icons.kitchen_outlined,
                onTap: () => _q.setFilter('status', '${s['_id']}'),
              ),
          ]),
          gap,
        ],
        FilterToolbar(
          query: _q,
          searchHint: 'Bag or inventory code',
          filters: [
            FilterOption('status', 'Status', storageStatusLabels.keys.toList(), labels: storageStatusLabels),
            const FilterOption('unitType', 'Unit', ['Bag', 'Bottle'], labels: {'Bag': 'Raw bags', 'Bottle': 'Pasteurized bottles'}),
            const FilterOption('pendingTransfer', 'Transfer', ['true', 'false'], labels: {'true': 'Pending transfer', 'false': 'No pending transfer'}),
          ],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No inventory records.',
          columns: [
            TableCol('Code', (r) => Text('${r['bagCode'] ?? r['inventoryCode']}'), sortKey: 'inventoryCode',
                text: (r) => '${r['bagCode'] ?? r['inventoryCode']}'),
            TableCol.field('Unit', 'unitType'),
            TableCol('Location', (r) => Text('${r['facility'] ?? ''} / ${r['storageUnit'] ?? 'â€”'}', overflow: TextOverflow.ellipsis),
                sortKey: 'storageUnit', flex: 2, text: (r) => '${r['facility'] ?? ''} / ${r['storageUnit'] ?? ''}'),
            TableCol('Donation', (r) {
              final d = mapOf(r['donation']);
              return Text(d.isEmpty ? 'â€”' : '${d['donationCode']} Â· ${statusLabel('${d['screeningStatus']}')}', overflow: TextOverflow.ellipsis);
            }, flex: 2, text: (r) => '${mapOf(r['donation'])['donationCode'] ?? ''}'),
            TableCol('Stored', (r) => Text(day(r['storageDate'])), sortKey: 'storageDate', text: (r) => day(r['storageDate'])),
            TableCol('Expires', (r) => Text(day(r['expirationDate'])), sortKey: 'expirationDate', text: (r) => day(r['expirationDate'])),
            TableCol('Volume', (r) => Text(ml(r['currentVolumeMl'])), sortKey: 'currentVolumeMl', numeric: true, text: (r) => ml(r['currentVolumeMl'])),
            TableCol('Status', (r) {
              final p = mapOf(r['pendingTransfer']);
              return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                StatusBadge(_storageLabel(r['status'])),
                if (p.isNotEmpty)
                  Text('Pending: to ${p['toStorageUnit'] ?? '(disposal)'} as ${_storageLabel(p['toStatus'])}', style: Theme.of(context).textTheme.bodySmall),
              ]);
            }, sortKey: 'status', flex: 2, text: (r) => _storageLabel(r['status'])),
          ],
          bulkActions: [
            if (_canMove) ...[
              BulkAction('Start transfer', Icons.move_up, _startTransfer),
              BulkAction('Confirm receipt', Icons.check, _confirm),
              BulkAction('Cancel transfer', Icons.undo, _cancel),
            ],
          ],
        ),
      ],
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
    int rank(Map u) => u['purpose'] == _toStatus ? 0 : 1;
    final units = [..._units]..sort((a, b) => rank(a).compareTo(rank(b)));
    return AlertDialog(
      scrollable: true,
      title: Text('Transfer ${widget.count} item(s)'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ErrorBanner(_error!),
          DropdownButtonFormField<String>(
            initialValue: _toStatus,
            decoration: const InputDecoration(labelText: 'New status'),
            items: [for (final t in widget.targets) DropdownMenuItem(value: t, child: Text(_storageLabel(t)))],
            onChanged: (v) => setState(() => _toStatus = v),
          ),
          if (_toStatus == 'AwaitingPasteurization') const InfoBanner('Only milk from donors whose screening is Cleared can be moved here.'),
          if (!_disposal)
            DropdownButtonFormField<String>(
              initialValue: _unitId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Destination storage unit'),
              items: [
                for (final u in units)
                  DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} Â· ${u['name']} (${u['facility']}, ${u['purpose']})')),
              ],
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
        FilledButton(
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

// ============================================================ storage units

/// Admin: freezers and refrigerators. Units are deactivated, never deleted.
class StorageUnitsPage extends StatefulWidget {
  const StorageUnitsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StorageUnitsPage> createState() => _StorageUnitsPageState();
}

class _StorageUnitsPageState extends State<StorageUnitsPage> {
  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/storage-units',
    params: const {'active': 'all'},
    searchKeys: const ['code', 'name', 'facility'],
    sortKey: 'code',
    ascending: true,
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _edit([RecordRow? unit]) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _UnitDialog(unit: unit));
    if (body == null) return;
    try {
      if (unit == null) {
        await widget.auth.api.post('/storage-units', body: body);
      } else {
        await widget.auth.api.patch('/storage-units/${unit['_id']}', body: body);
      }
      if (mounted) showSnack(context, 'Storage unit saved.');
      await _q.refresh();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Storage Facilities',
      subtitle: 'Storage temperatures follow the official milk bank protocol. MilkLink does not set them.',
      actions: [FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add), label: const Text('Add unit'))],
      children: [
        FilterToolbar(query: _q, searchHint: 'Code, name or facility', filters: const [
          FilterOption('type', 'Type', ['Freezer', 'Refrigerator']),
          FilterOption('purpose', 'Intended content', storageUnitPurposes),
          FilterOption('active', 'State', ['true', 'false'], labels: {'true': 'Active', 'false': 'Deactivated'}),
        ]),
        PortalTable(
          query: _q,
          emptyMessage: "No storage units yet. Add the milk bank's freezers and refrigerators.",
          onRowTap: _edit,
          columns: [
            TableCol.field('Code', 'code', sortKey: 'code'),
            TableCol.field('Name', 'name', sortKey: 'name', flex: 2),
            TableCol.field('Facility', 'facility', sortKey: 'facility'),
            TableCol.field('Type', 'type', sortKey: 'type'),
            TableCol('Intended content', (r) => Text(statusLabel('${r['purpose']}')), sortKey: 'purpose', text: (r) => statusLabel('${r['purpose']}')),
            TableCol('State', (r) => Align(alignment: Alignment.centerLeft, child: StatusBadge(r['active'] == true ? 'Active' : 'Deactivated')),
                text: (r) => r['active'] == true ? 'Active' : 'Deactivated'),
          ],
          rowActions: [RowAction('Edit', Icons.edit_outlined, _edit)],
        ),
      ],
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
        width: 640,
        child: Form(
          key: _form,
          child: SingleChildScrollView(
            child: FormGrid(maxColumns: 2, children: [
              FormSpan(TextFormField(
                controller: _code,
                enabled: !editing,
                decoration: const InputDecoration(labelText: 'Code (e.g. FRZ-01)'),
                validator: (v) => RegExp(r'^[A-Za-z0-9-]{2,30}$').hasMatch((v ?? '').trim()) ? null : '2-30 letters, numbers or dashes',
              )),
              FormSpan(TextFormField(
                  controller: _name, maxLength: 100, decoration: const InputDecoration(labelText: 'Name'), validator: (v) => Validators.required(v, 'Name'))),
              FormSpan(TextFormField(
                  controller: _facility,
                  maxLength: 100,
                  decoration: const InputDecoration(labelText: 'Facility'),
                  validator: (v) => Validators.required(v, 'Facility'))),
              FormSpan(DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Type'),
                items: [for (final t in const ['Freezer', 'Refrigerator']) DropdownMenuItem(value: t, child: Text(t))],
                onChanged: (v) => _type = v ?? _type,
              )),
              FormSpan(DropdownButtonFormField<String>(
                initialValue: _purpose,
                decoration: const InputDecoration(labelText: 'Intended content'),
                items: [for (final p in storageUnitPurposes) DropdownMenuItem(value: p, child: Text(statusLabel(p)))],
                onChanged: (v) => _purpose = v ?? _purpose,
              )),
              FormSpan(TextFormField(controller: _notes, maxLength: 500, decoration: const InputDecoration(labelText: 'Notes (optional)'))),
              if (editing)
                FormSpan(SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Active'), value: _active, onChanged: (v) => setState(() => _active = v)),
                    span: 2),
            ]),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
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
