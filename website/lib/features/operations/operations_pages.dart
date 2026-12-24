import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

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
        FilterToolbar(query: _q, searchHint: 'Batch number or donation reference', filters: [FilterOption('status', 'Stage', statuses)]),
        PortalTable(
          query: _q,
          onRowTap: (r) => milkLinkGo(context, '/app/batches/${r['_id']}'),
          columns: [
            TableCol.field('Batch', 'batchNumber', sortKey: 'batchNumber'),
            TableCol('Created', (r) => Text(day(r['createdAt'])), sortKey: 'createdAt', text: (r) => day(r['createdAt'])),
            TableCol('Created by', (r) => Text('${mapOf(r['createdBy'])['fullName'] ?? '—'}'), text: (r) => '${mapOf(r['createdBy'])['fullName'] ?? ''}'),
            TableCol('Donations', (r) => Text('${r['donationCount'] ?? '—'}'), numeric: true, text: (r) => '${r['donationCount'] ?? ''}'),
            TableCol('Donor refs', (r) => Text(((r['donorReferences'] as List?) ?? const []).join(', '), overflow: TextOverflow.ellipsis), flex: 2,
                text: (r) => ((r['donorReferences'] as List?) ?? const []).join(', ')),
            TableCol('Volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
            TableCol.status('Stage', 'status', sortKey: 'status'),
          ],
          rowActions: [RowAction('Open batch', Icons.open_in_new, (r) => milkLinkGo(context, '/app/batches/${r['_id']}'))],
        ),
      ],
    );
  }
}
