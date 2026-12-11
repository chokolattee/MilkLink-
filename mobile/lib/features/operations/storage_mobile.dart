import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import 'collection_mobile.dart';

String storageLabel(dynamic s) => storageStatusLabels['$s'] ?? '$s';

/// Why the selected items cannot start a transfer together, or null when they can.
String? transferStartError(List<Map<String, dynamic>> rows) {
  if (rows.any((i) => i['status'] == 'Disposed')) return 'Disposed items cannot be moved.';
  if (rows.any((i) => i['pendingTransfer'] != null)) return 'Some selected items already have a pending transfer.';
  if (commonTargets(rows.map((i) => '${i['status']}')).isEmpty) return 'The selected items cannot be moved together.';
  return null;
}

/// Inventory card; tap selects it when selection is on.
Widget _inventoryCard(Map<String, dynamic> r, {required bool selected, required VoidCallback onTap}) {
  final p = mapOf(r['pendingTransfer']);
  final d = mapOf(r['donation']);
  return RecordCard(
    leading: Icon(selected ? Icons.check_box : Icons.check_box_outline_blank, color: selected ? MilkLinkColors.primary : null),
    title: '${r['bagCode'] ?? r['inventoryCode']}',
    subtitle: '${r['unitType'] == 'Bottle' ? 'Pasteurized bottle' : 'Raw bag'} Â· ${ml(r['currentVolumeMl'])}',
    status: storageLabel(r['status']),
    lines: [
      (Icons.kitchen_outlined, '${r['facility'] ?? ''} / ${r['storageUnit'] ?? 'â€”'}'),
      if (d.isNotEmpty) (Icons.inventory_2_outlined, '${d['donationCode']} Â· screening ${statusLabel('${d['screeningStatus']}').toLowerCase()}'),
      (Icons.event, 'Stored ${day(r['storageDate'])}${r['expirationDate'] == null ? '' : ' Â· expires ${day(r['expirationDate'])}'}'),
      if (p.isNotEmpty) (Icons.move_down, 'Pending: to ${p['toStorageUnit'] ?? '(disposal)'} as ${storageLabel(p['toStatus'])}'),
    ],
    onTap: onTap,
  );
}

/// Bulk action bar shown while items are selected.
Widget _selectionBar(BuildContext context, int count, VoidCallback clear, List<(String, IconData, VoidCallback)> actions) => SafeArea(
      child: Material(
        elevation: 8,
        color: MilkLinkColors.paleBlue,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            IconButton(tooltip: 'Clear selection', onPressed: clear, icon: const Icon(Icons.close)),
            Expanded(child: Text('$count selected', style: Theme.of(context).textTheme.titleSmall)),
            for (final (label, icon, run) in actions) IconButton(tooltip: label, onPressed: run, icon: Icon(icon)),
          ]),
        ),
      ),
    );

class StorageMobile extends StatefulWidget {
  const StorageMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StorageMobile> createState() => _StorageMobileState();
}

class _StorageMobileState extends State<StorageMobile> {
  late final MobileListQuery _q = MobileListQuery.get(_api, '/inventory', sortKey: 'storageDate', filters: const {'status': 'PendingScreening'});
  final Map<String, Map<String, dynamic>> _selected = {};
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
      // The summary needs storage, inventory or laboratory permission; the list still works.
    }
  }

  Future<void> _post(String path, Map<String, dynamic> body, String done) async {
    final ok = await runAction(context, () => _api.post(path, body: body), done);
    if (!ok || !mounted) return;
    setState(_selected.clear);
    await Future.wait([_q.refresh(), _loadSummary()]);
  }

  void _toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));

  Future<void> _start() async {
    final rows = _selected.values.toList();
    final err = transferStartError(rows);
    if (err != null) return _toast(err);
    final body = await showOpsSheet<Map<String, dynamic>>(
        context, TransferSheet(api: _api, targets: commonTargets(rows.map((i) => '${i['status']}')), count: rows.length));
    if (body != null && mounted) {
      await _post('/inventory/transfers', {...body, 'inventoryIds': _selected.keys.toList()}, 'Transfer started. The receiving side must confirm it.');
    }
  }

  Future<void> _confirm() async {
    if (_selected.values.any((i) => i['pendingTransfer'] == null)) return _toast('Select only items with a pending transfer.');
    final ok = await showConfirmSheet(context,
        title: 'Confirm receipt?', message: 'Confirm that you received ${_selected.length} item(s) at the destination.', confirm: 'Confirm receipt');
    if (ok && mounted) await _post('/inventory/transfers/confirm', {'inventoryIds': _selected.keys.toList()}, 'Transfer confirmed.');
  }

  Future<void> _cancel() async {
    if (_selected.values.any((i) => i['pendingTransfer'] == null)) return _toast('Select only items with a pending transfer.');
    final remarks = await showReasonSheet(context,
        title: 'Cancel transfer', message: '${_selected.length} item(s) selected.', confirm: 'Cancel transfer', label: 'Remarks', destructive: true);
    if (remarks != null && mounted) await _post('/inventory/transfers/cancel', {'inventoryIds': _selected.keys.toList(), 'remarks': remarks}, 'Transfer cancelled.');
  }

  Future<void> _expire() async {
    try {
      final r = await _api.post('/inventory/expire');
      if (!mounted) return;
      _toast('${mapOf(r.data)['expired']} bottle(s) marked Expired.');
      await Future.wait([_q.refresh(), _loadSummary()]);
    } catch (e) {
      if (mounted) _toast(errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final canExpire = widget.auth.user!.can(['inventory.manage', 'storage.manage']);
    return Scaffold(
      backgroundColor: Colors.transparent,
      bottomNavigationBar: _selected.isEmpty
          ? null
          : _selectionBar(context, _selected.length, () => setState(_selected.clear), [
              ('Start transfer', Icons.move_up, _start),
              ('Confirm receipt', Icons.check, _confirm),
              ('Cancel transfer', Icons.undo, _cancel),
            ]),
      body: RecordList(
        query: _q,
        searchHint: 'Bag or inventory code',
        emptyMessage: 'No inventory records.',
        header: [
          if (_summary.isNotEmpty)
            SizedBox(
              height: 56,
              child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
                for (final s in _summary)
                  Padding(
                    padding: const EdgeInsets.all(4),
                    child: ActionChip(
                      label: Text('${storageLabel(s['_id'])}: ${s['count']} Â· ${ml(s['volumeMl'])}'),
                      onPressed: () => _q.apply(filters: {..._q.filters, 'status': '${s['_id']}'}),
                    ),
                  ),
              ]),
            ),
          Inset(Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton.icon(onPressed: () => milkLinkGo(context, Modules.transfers.path), icon: const Icon(Icons.move_down), label: const Text('Pending transfers')),
            if (canExpire) OutlinedButton.icon(onPressed: _expire, icon: const Icon(Icons.event_busy), label: const Text('Mark expired bottles')),
          ])),
          if (_canMove) const Inset(Text('Tap items to select them, then start, confirm or cancel a transfer.')),
        ],
        filters: [
          MobileFilter('status', 'Status', storageStatusLabels.keys.toList(), labels: storageStatusLabels),
          const MobileFilter('unitType', 'Unit', ['Bag', 'Bottle'], labels: {'Bag': 'Raw bags', 'Bottle': 'Pasteurized bottles'}),
          const MobileFilter('pendingTransfer', 'Transfer', ['true', 'false'], labels: {'true': 'Pending transfer', 'false': 'No pending transfer'}),
        ],
        sorts: const [
          MobileSort('storageDate', 'Newest first'),
          MobileSort('expirationDate', 'Expiring first', ascending: true),
          MobileSort('currentVolumeMl', 'Largest volume'),
        ],
        itemBuilder: (context, r) {
          final id = '${r['_id']}';
          return _inventoryCard(r,
              selected: _selected.containsKey(id),
              onTap: !_canMove
                  ? () {}
                  : () => setState(() {
                        if (_selected.remove(id) == null) _selected[id] = r;
                      }));
        },
      ),
    );
  }
}

class TransferSheet extends StatefulWidget {
  const TransferSheet({super.key, required this.api, required this.targets, required this.count});
  final ApiClient api;
  final List<String> targets;
  final int count;

  @override
  State<TransferSheet> createState() => _TransferSheetState();
}

class _TransferSheetState extends State<TransferSheet> {
  String? _toStatus;
  String? _unitId;
  final _remarks = TextEditingController();

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  bool get _disposal => _toStatus == 'Disposed';
  bool get _valid => _toStatus != null && (_disposal ? _remarks.text.trim().isNotEmpty : _unitId != null);

  @override
  Widget build(BuildContext context) {
    return opsSheet(context, 'Transfer ${widget.count} item(s)', [
      DropdownButtonFormField<String>(
        initialValue: _toStatus,
        decoration: const InputDecoration(labelText: 'New status'),
        items: [for (final t in widget.targets) DropdownMenuItem(value: t, child: Text(storageLabel(t)))],
        onChanged: (v) => setState(() => _toStatus = v),
      ),
      if (_toStatus == 'AwaitingPasteurization') const InfoBanner('Only milk from donors whose screening is Cleared can be moved here.'),
      if (_toStatus != null && !_disposal)
        StorageUnitField(
          key: ValueKey(_toStatus),
          api: widget.api,
          value: _unitId,
          purpose: _toStatus,
          label: 'Destination storage unit',
          onChanged: (v) => setState(() => _unitId = v),
        ),
      TextField(
        controller: _remarks,
        maxLength: 1000,
        maxLines: 2,
        decoration: InputDecoration(labelText: _disposal ? 'Reason for disposal (required)' : 'Remarks (optional)'),
        onChanged: (_) => setState(() {}),
      ),
      FilledButton(
        style: wideButton,
        onPressed: _valid
            ? () => Navigator.pop(context, <String, dynamic>{
                  'toStatus': _toStatus,
                  if (!_disposal) 'toStorageUnitId': _unitId,
                  if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
                })
            : null,
        child: const Text('Start transfer'),
      ),
    ]);
  }
}

/// Transfers waiting for the receiving side: select, then confirm or cancel.
class TransfersMobile extends StatefulWidget {
  const TransfersMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<TransfersMobile> createState() => _TransfersMobileState();
}

class _TransfersMobileState extends State<TransfersMobile> {
  late final MobileListQuery _q = MobileListQuery.get(widget.auth.api, '/inventory', sortKey: 'storageDate', fixed: const {'pendingTransfer': 'true'});
  final Set<String> _selected = {};

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _bulk(String path, {required String title, required String done, bool destructive = false}) async {
    final message = '${_selected.length} unit(s) selected. Each one is recorded in its movement history.';
    String? remarks;
    if (destructive) {
      remarks = await showReasonSheet(context, title: title, message: message, confirm: title, label: 'Remarks', destructive: true);
      if (remarks == null) return;
    } else {
      final ok = await showConfirmSheet(context, title: title, message: message, confirm: title);
      if (!ok) return;
    }
    if (!mounted) return;
    final ok = await runAction(context, () => widget.auth.api.post('/inventory/transfers/$path', body: {
          'inventoryIds': _selected.toList(),
          if (remarks != null && remarks.isNotEmpty) 'remarks': remarks,
        }), done);
    if (ok && mounted) {
      setState(_selected.clear);
      await _q.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      bottomNavigationBar: _selected.isEmpty
          ? null
          : _selectionBar(context, _selected.length, () => setState(_selected.clear), [
              ('Confirm received', Icons.check, () => _bulk('confirm', title: 'Confirm received', done: 'Transfers confirmed.')),
              ('Cancel transfer', Icons.undo, () => _bulk('cancel', title: 'Cancel transfer', done: 'Transfers cancelled.', destructive: true)),
            ]),
      body: RecordList(
        query: _q,
        searchHint: 'Inventory or bag code',
        emptyMessage: 'No transfers are waiting for confirmation.',
        header: const [Inset(Text('Milk moved between storage units waits here until the receiving side confirms it. Tap items to select them.'))],
        filters: const [MobileFilter('unitType', 'Unit', ['Bag', 'Bottle'])],
        itemBuilder: (context, r) {
          final id = '${r['_id']}';
          return _inventoryCard(r, selected: _selected.contains(id), onTap: () => setState(() => _selected.contains(id) ? _selected.remove(id) : _selected.add(id)));
        },
      ),
    );
  }
}
