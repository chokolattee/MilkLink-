import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../staff/profile_scan_mobile.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';

/// One donation inventory record (the donation itself; no bags or bottles).
/// Records in a batch get an action sheet (open batch, print batch label)
/// when [onBatchActions] is set.
Widget _inventoryCard(BuildContext context, Map<String, dynamic> r, {void Function(Map<String, dynamic> batch)? onBatchActions}) {
  final b = mapOf(r['batch']);
  final batchId = b['_id'] ?? b['id'];
  return RecordCard(
    onTap: () => milkLinkGo(context, '/app/donations/${r['_id']}'),
    onActions: onBatchActions == null || batchId == null ? null : () => onBatchActions(b),
    title: '${r['donationCode']}',
    subtitle: '${donorReferenceText(r['donor'])} · ${donationVolumeText(r)}',
    status: milkStageLetters['${r['milkStage']}'] == null ? inventoryStateLabel(r['inventoryState']) : 'Stage ${milkStageLetters['${r['milkStage']}']}',
    lines: [
      (Icons.flag_outlined, milkStageLabel(r['milkStage'])),
      (Icons.kitchen_outlined, '${r['facility'] ?? ''} / ${r['storageUnit'] ?? '—'}'),
      (Icons.science_outlined, b.isEmpty ? 'Not assigned to a batch' : 'Batch ${b['batchNumber']}'),
      (Icons.event, 'Collected ${day(r['collectionDate'])} · stored ${day(r['storageDate'])}'),
      if (shelfLifeText(r['shelfLife']).isNotEmpty) (Icons.timelapse, shelfLifeText(r['shelfLife'])),
    ],
  );
}

/// Donation inventory by Stage A-D, view only. Milk enters Stage A or B when a
/// collection is recorded and moves on only through the donor screening
/// decision and the batch steps; it is never moved by hand.
class StorageMobile extends StatefulWidget {
  const StorageMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StorageMobile> createState() => _StorageMobileState();
}

class _StorageMobileState extends State<StorageMobile> {
  late final MobileListQuery _q = MobileListQuery.get(_api, '/inventory', sortKey: 'storageDate');
  /// Volume per stage A-D, from /inventory/stages.
  List<Map<String, dynamic>> _stages = [];

  ApiClient get _api => widget.auth.api;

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
      final st = asMaps(mapOf((await _api.get('/inventory/stages')).data)['stages']);
      if (mounted) setState(() => _stages = st);
    } catch (_) {
      // Optional; hidden without permission.
    }
  }

  /// Actions for a donation's batch: open it, or print its QR label
  /// (staff who handle batches or storage, same rule as batch details).
  void _batchActions(Map<String, dynamic> batch) {
    final id = '${batch['_id'] ?? batch['id']}';
    final canPrint = canPrintBatchLabel(widget.auth.user!);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('Batch ${batch['batchNumber'] ?? ''}', style: Theme.of(sheet).textTheme.titleMedium)),
          ListTile(
            leading: const Icon(Icons.open_in_new),
            title: const Text('Open batch details'),
            onTap: () {
              Navigator.pop(sheet);
              milkLinkGo(context, '${Modules.batches.path}/$id');
            },
          ),
          if (canPrint)
            ListTile(
              leading: const Icon(Icons.print_outlined),
              title: const Text('Print batch label'),
              onTap: () {
                Navigator.pop(sheet);
                printBatchLabel(context, _api, id);
              },
            ),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Donation, donor or batch reference',
      emptyMessage: 'No inventory records.',
      header: [
        // Donation and batch QR codes resolve on the server (permission-checked).
        if (widget.auth.user!.can(const ['batches:view', 'donations:view']))
          Inset(OutlinedButton.icon(
            style: wideOutlined,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScanMobile(auth: widget.auth))),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan a donation or batch QR code'),
          )),
        // The mobile app has no fridge screen; this lists each pasteurized fridge's batches for labelling.
        if (canPrintBatchLabel(widget.auth.user!))
          Inset(OutlinedButton.icon(
            style: wideOutlined,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => _FridgeBatchLabelsMobile(api: _api))),
            icon: const Icon(Icons.print_outlined),
            label: const Text('Batch labels by fridge'),
          )),
        if (_stages.isNotEmpty)
          SizedBox(
            height: 56,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 12), children: [
              for (final s in _stages)
                Padding(
                  padding: const EdgeInsets.all(4),
                  child: ActionChip(
                    avatar: Text('${milkStageLetters[s['stage']] ?? ''}'),
                    label: Text([
                      '${statusLabel('${s['stage']}')}: ${ml(s['volumeMl'])} (${s['donations'] ?? 0})',
                      if (s['dispensable'] != null) 'dispensable ${ml(mapOf(s['dispensable'])['volumeMl'])}',
                      if (((mapOf(s['nearExpiration'])['batches'] as num?) ?? 0) > 0) 'near expiry ${mapOf(s['nearExpiration'])['batches']}',
                      if (((mapOf(s['expired'])['batches'] as num?) ?? 0) > 0) 'expired ${mapOf(s['expired'])['batches']}',
                    ].join(' · ')),
                    onPressed: () => _q.apply(filters: {..._q.filters, 'stage': '${s['stage']}'}),
                  ),
                ),
            ]),
          ),
      ],
      filters: const [
        MobileFilter('stage', 'Stage', milkStages, labels: milkStageLabels),
        MobileFilter('assigned', 'Batch', ['false', 'true'], labels: {'false': 'Not in a batch', 'true': 'Assigned to a batch'}),
      ],
      sorts: const [
        MobileSort('storageDate', 'Newest first'),
        MobileSort('collectionDate', 'Oldest collection first', ascending: true),
        MobileSort('totalVolumeMl', 'Largest volume'),
      ],
      itemBuilder: (context, r) => _inventoryCard(context, r, onBatchActions: _batchActions),
    );
  }
}

/// Pasteurized fridges and the batches they hold, each with a print button
/// for its QR label (the same label as the batch details screen).
class _FridgeBatchLabelsMobile extends StatefulWidget {
  const _FridgeBatchLabelsMobile({required this.api});
  final ApiClient api;

  @override
  State<_FridgeBatchLabelsMobile> createState() => _FridgeBatchLabelsMobileState();
}

class _FridgeBatchLabelsMobileState extends State<_FridgeBatchLabelsMobile> {
  List<Map<String, dynamic>>? _units;
  Map<String, dynamic>? _unit;
  List<Map<String, dynamic>>? _batches;
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.get('/storage-units', query: const {'storageType': 'Pasteurized'}).then((r) {
      if (mounted) setState(() => _units = asMaps(r.data));
    }, onError: (Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  Future<void> _open(Map<String, dynamic> unit) async {
    setState(() {
      _unit = unit;
      _batches = null;
      _error = null;
    });
    try {
      // First 100 batches kept in this fridge (the API page limit), pasteurized stages only.
      final res = await widget.api.get('/batches', query: {'storageUnit': '${unit['code']}', 'limit': '100'});
      final list = asMaps(res.data).where((b) => b['stage'] == 'PasteurizedAwaitingCulture' || b['stage'] == 'PasteurizedForDispensing').toList();
      if (mounted) setState(() => _batches = list);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final unit = _unit;
    return PopScope(
      canPop: unit == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          setState(() {
            _unit = null;
            _error = null;
          });
        }
      },
      child: Scaffold(
        appBar: AppBar(title: Text(unit == null ? 'Batch labels by fridge' : '${unit['name']}')),
        body: _error != null
            ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!)))
            : unit == null
                ? _list(_units, 'No pasteurized fridges.', (u) => ListTile(
                      leading: const Icon(Icons.kitchen_outlined),
                      title: Text('${u['name']}'),
                      subtitle: Text('${u['code']}'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _open(u),
                    ))
                : _list(_batches, 'No pasteurized batch is stored in this fridge.', (b) {
                    final id = '${b['_id'] ?? b['id']}';
                    return ListTile(
                      leading: const Icon(Icons.science_outlined),
                      title: Text('${b['batchNumber'] ?? '—'}'),
                      subtitle: Text('${b['donationCount'] ?? 0} donation(s) · ${ml(b['totalVolumeMl'])} · ${milkStageLabel(b['stage'])}'),
                      trailing: IconButton(
                        tooltip: 'Print batch label',
                        icon: const Icon(Icons.print_outlined),
                        onPressed: () => printBatchLabel(context, widget.api, id),
                      ),
                    );
                  }),
      ),
    );
  }

  Widget _list(List<Map<String, dynamic>>? items, String empty, Widget Function(Map<String, dynamic>) tile) {
    if (items == null) return const Center(child: CircularProgressIndicator());
    if (items.isEmpty) return Center(child: Text(empty));
    return ListView(children: [for (final i in items) tile(i)]);
  }
}
