import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import '../../components/cards.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';

String storageLabel(dynamic s) => storageStatusLabels['$s'] ?? '$s';

/// One inventory record: a raw bag or a pasteurized bottle.
Widget _inventoryCard(Map<String, dynamic> r) {
  final d = mapOf(r['donation']);
  final b = mapOf(r['batch']);
  return RecordCard(
    title: '${r['bagCode'] ?? r['inventoryCode']}',
    subtitle: '${r['unitType'] == 'Bottle' ? 'Pasteurized bottle' : 'Raw bag'} · ${ml(r['currentVolumeMl'])}',
    status: storageLabel(r['status']),
    lines: [
      (Icons.kitchen_outlined, '${r['facility'] ?? ''} / ${r['storageUnit'] ?? '—'}'),
      if (d.isNotEmpty) (Icons.inventory_2_outlined, '${d['donationCode']} · screening ${statusLabel('${d['screeningStatus']}').toLowerCase()}'),
      if (b.isNotEmpty) (Icons.science_outlined, 'Batch ${b['batchNumber']}'),
      (Icons.event, 'Stored ${day(r['storageDate'])}${r['expirationDate'] == null ? '' : ' · expires ${day(r['expirationDate'])}'}'),
    ],
  );
}

/// Stored milk, view only. Milk enters storage by receiving a collected donation
/// (donation detail) and by pasteurization (batches); it is not moved by hand.
class StorageMobile extends StatefulWidget {
  const StorageMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StorageMobile> createState() => _StorageMobileState();
}

class _StorageMobileState extends State<StorageMobile> {
  late final MobileListQuery _q = MobileListQuery.get(_api, '/inventory', sortKey: 'storageDate', filters: const {'unitType': 'Bag'});
  List<Map<String, dynamic>> _summary = [];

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
      final s = asMaps((await _api.get('/inventory/summary')).data);
      if (mounted) setState(() => _summary = s);
    } catch (_) {
      // The summary needs storage, inventory or laboratory permission; the list still works.
    }
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Bag or bottle code',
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
                    label: Text('${storageLabel(s['_id'])}: ${s['count']} · ${ml(s['volumeMl'])}'),
                    onPressed: () => _q.apply(filters: {..._q.filters, 'status': '${s['_id']}'}),
                  ),
                ),
            ]),
          ),
      ],
      filters: [
        const MobileFilter('unitType', 'Inventory', ['Bag', 'Bottle'], labels: {'Bag': 'Unpasteurized', 'Bottle': 'Pasteurized'}),
        MobileFilter('status', 'Status', storageStatusLabels.keys.toList(), labels: storageStatusLabels),
      ],
      sorts: const [
        MobileSort('storageDate', 'Newest first'),
        MobileSort('expirationDate', 'Expiring first', ascending: true),
        MobileSort('currentVolumeMl', 'Largest volume'),
      ],
      itemBuilder: (context, r) => _inventoryCard(r),
    );
  }
}
