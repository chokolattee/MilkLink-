import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

// ============================================================ batches by stage

enum BatchView { laboratory, pasteurization }

/// Batch tables for laboratory and pasteurization staff. The batch detail page
/// (step forms, results, final approval) opens from a row.
class BatchStagePage extends StatefulWidget {
  const BatchStagePage({super.key, required this.auth, required this.view});
  final AuthController auth;
  final BatchView view;

  @override
  State<BatchStagePage> createState() => _BatchStagePageState();
}

class _BatchStagePageState extends State<BatchStagePage> {
  bool get _lab => widget.view == BatchView.laboratory;

  late final PagedQuery _q = PagedQuery(
    api: widget.auth.api,
    path: '/batches',
    sortKey: 'createdAt',
    filters: {'status': _lab ? 'PrePasteurizationTesting' : 'Pasteurization'},
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final statuses = _lab
        ? const ['PrePasteurizationTesting', 'PostPasteurizationTesting', 'Cooling', 'PendingApproval', 'Approved', 'Rejected']
        : const ['Draft', 'Pasteurization', 'Cooling', 'PendingApproval', 'Approved', 'Rejected'];
    return PortalPage(
      title: _lab ? 'Laboratory Records' : 'Pasteurization',
      subtitle: _lab
          ? 'Batches waiting for pre- and post-pasteurization tests, and their results. Open a batch to record a result.'
          : 'Batches being pasteurized and cooled. Open a batch to record a step.',
      actions: [
        if (!_lab && widget.auth.user!.can(['pasteurization.manage']))
          FilledButton.icon(onPressed: () => milkLinkGo(context, '/app/batches/new'), icon: const Icon(Icons.add), label: const Text('New batch')),
        OutlinedButton.icon(onPressed: () => milkLinkGo(context, Modules.batches.path), icon: const Icon(Icons.science_outlined), label: const Text('All batches')),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: 'Batch number or bag code', filters: [FilterOption('status', 'Stage', statuses)]),
        PortalTable(
          query: _q,
          onRowTap: (r) => milkLinkGo(context, '/app/batches/${r['_id']}'),
          columns: [
            TableCol.field('Batch', 'batchNumber', sortKey: 'batchNumber'),
            TableCol('Created', (r) => Text(day(r['createdAt'])), sortKey: 'createdAt', text: (r) => day(r['createdAt'])),
            TableCol('Created by', (r) => Text('${mapOf(r['createdBy'])['fullName'] ?? 'â€”'}'), text: (r) => '${mapOf(r['createdBy'])['fullName'] ?? ''}'),
            TableCol('Bottles', (r) => Text('${(r['bottles'] as List?)?.length ?? 'â€”'}'), numeric: true, text: (r) => '${(r['bottles'] as List?)?.length ?? ''}'),
            TableCol('Volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
            TableCol.status('Stage', 'status', sortKey: 'status'),
          ],
          rowActions: [RowAction('Open batch', Icons.open_in_new, (r) => milkLinkGo(context, '/app/batches/${r['_id']}'))],
        ),
      ],
    );
  }
}

// ============================================================ storage transfers

/// Transfers waiting for the receiving side. Select rows to confirm or cancel them together.
class TransfersPage extends StatefulWidget {
  const TransfersPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<TransfersPage> createState() => _TransfersPageState();
}

class _TransfersPageState extends State<TransfersPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/inventory', sortKey: 'storageDate', fixed: const {'pendingTransfer': 'true'})..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _bulk(String path, List<RecordRow> rows, {required String title, required String done, bool destructive = false}) async {
    final remarks = await showDecisionDialog(context,
        title: title,
        message: '${rows.length} unit${rows.length == 1 ? '' : 's'} selected. Each one is recorded in its movement history.',
        confirm: title,
        requireReason: destructive,
        reasonLabel: 'Remarks',
        destructive: destructive);
    if (remarks == null) return;
    try {
      await widget.auth.api.post('/inventory/transfers/$path', body: {
        'inventoryIds': [for (final r in rows) '${r['_id']}'],
        if (remarks.isNotEmpty) 'remarks': remarks,
      });
      if (mounted) showSnack(context, done);
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Storage Transfers',
      subtitle: 'Milk moved between storage units waits here until the receiving side confirms it.',
      actions: [
        OutlinedButton.icon(onPressed: () => milkLinkGo(context, Modules.storage.path), icon: const Icon(Icons.kitchen_outlined), label: const Text('Start a transfer')),
      ],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Inventory or bag code',
          filters: const [FilterOption('unitType', 'Unit', ['Bag', 'Bottle'])],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No transfers are waiting for confirmation.',
          columns: [
            TableCol.field('Code', 'inventoryCode', sortKey: 'inventoryCode'),
            TableCol.field('Unit', 'unitType'),
            TableCol('From', (r) => Text('${r['facility'] ?? ''} / ${r['storageUnit'] ?? ''}'), sortKey: 'facility', flex: 2,
                text: (r) => '${r['facility'] ?? ''} / ${r['storageUnit'] ?? ''}'),
            TableCol('To', (r) {
              final t = mapOf(r['pendingTransfer']);
              return Text('${t['toFacility'] ?? ''} / ${t['toStorageUnit'] ?? 'â€”'}');
            }, flex: 2, text: (r) => '${mapOf(r['pendingTransfer'])['toFacility'] ?? ''} / ${mapOf(r['pendingTransfer'])['toStorageUnit'] ?? ''}'),
            TableCol('New status', (r) => StatusBadge('${mapOf(r['pendingTransfer'])['toStatus'] ?? ''}'),
                text: (r) => '${mapOf(r['pendingTransfer'])['toStatus'] ?? ''}'),
            TableCol('Volume', (r) => Text(ml(r['currentVolumeMl'])), numeric: true, text: (r) => ml(r['currentVolumeMl'])),
            TableCol('Started', (r) => Text(when(mapOf(r['pendingTransfer'])['initiatedAt'])),
                text: (r) => when(mapOf(r['pendingTransfer'])['initiatedAt'])),
          ],
          bulkActions: [
            BulkAction('Confirm received', Icons.check, (rows) => _bulk('confirm', rows, title: 'Confirm received', done: 'Transfers confirmed.')),
            BulkAction('Cancel transfer', Icons.undo,
                (rows) => _bulk('cancel', rows, title: 'Cancel transfer', done: 'Transfers cancelled.', destructive: true)),
          ],
        ),
      ],
    );
  }
}
