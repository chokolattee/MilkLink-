import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

String _stage(dynamic s) => batchStatusLabels['$s'] ?? '$s';

/// Batch QR input for handheld (keyboard-wedge) scanners. Returns the payload.
class BatchQrLookupDialog extends StatefulWidget {
  const BatchQrLookupDialog({super.key});

  @override
  State<BatchQrLookupDialog> createState() => _BatchQrLookupDialogState();
}

class _BatchQrLookupDialogState extends State<BatchQrLookupDialog> {
  final _c = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _submit() {
    if (!isBatchQr(_c.text)) {
      setState(() => _error = 'This is not a MilkLink batch QR code.');
      return;
    }
    Navigator.pop(context, _c.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Find batch by QR code'),
      content: SizedBox(
        width: 460,
        child: TextField(
          controller: _c,
          autofocus: true,
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(labelText: 'Scan the code with a QR scanner, or paste it', errorText: _error),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _submit, child: const Text('Open batch')),
      ],
    );
  }
}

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

  /// Opens a batch from its QR code, typed by a handheld (keyboard) scanner or
  /// pasted. The server checks batches:view and records the scan.
  Future<void> _findByQr() async {
    final payload = await showDialog<String>(context: context, builder: (_) => const BatchQrLookupDialog());
    if (payload == null || !mounted) return;
    try {
      final b = await resolveBatchQr(widget.auth.api, payload);
      if (mounted) milkLinkGo(context, '/app/batches/${b['id']}');
    } on ApiException catch (e) {
      if (mounted) showSnack(context, e.status == 404 ? 'No milk batch matches this code.' : e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Milk Batches',
      subtitle: 'Pasteurization batches from draft to final approval.',
      actions: [
        OutlinedButton.icon(onPressed: _findByQr, icon: const Icon(Icons.qr_code_scanner), label: const Text('Find by QR code')),
        if (widget.auth.user!.can(['pasteurization.manage']))
          FilledButton.icon(onPressed: () => milkLinkGo(context, '/app/batches/new'), icon: const Icon(Icons.add), label: const Text('New batch')),
      ],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Batch number or donation reference',
          filters: const [
            FilterOption('status', 'Processing', ['Draft', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling', 'PendingApproval', 'Approved', 'Rejected'],
                labels: batchStatusLabels),
            FilterOption('stage', 'Stage', milkStages, labels: milkStageLabels),
          ],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No batches yet.',
          onRowTap: (r) => milkLinkGo(context, '/app/batches/${r['_id']}'),
          columns: [
            TableCol.field('Batch', 'batchNumber', sortKey: 'batchNumber'),
            TableCol('Created', (r) => Text(day(r['createdAt'])), sortKey: 'createdAt', text: (r) => day(r['createdAt'])),
            TableCol('Donations', (r) => Text('${r['donationCount'] ?? asMaps(r['donations']).length}'), numeric: true,
                text: (r) => '${r['donationCount'] ?? ''}'),
            TableCol('Donation refs', (r) => Text(((r['donationReferences'] as List?) ?? const []).join(', '), overflow: TextOverflow.ellipsis),
                text: (r) => ((r['donationReferences'] as List?) ?? const []).join(', ')),
            TableCol('Donor refs', (r) => Text(((r['donorReferences'] as List?) ?? const []).join(', '), overflow: TextOverflow.ellipsis),
                text: (r) => ((r['donorReferences'] as List?) ?? const []).join(', ')),
            TableCol('Total volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
            TableCol('Stage', (r) => Text(r['stage'] == null ? 'Rejected' : milkStageLetters['${r['stage']}'] ?? '—'), text: (r) => milkStageLabel(r['stage'])),
            TableCol('Processing', (r) => Align(alignment: Alignment.centerLeft, child: StatusBadge(_stage(r['status']))), sortKey: 'status',
                text: (r) => _stage(r['status'])),
            TableCol('Lab', (r) => Text('${r['labStatus'] ?? 'Pending'}'), text: (r) => '${r['labStatus'] ?? ''}'),
            TableCol('Approval', (r) => Text('${r['approvalStatus'] ?? 'Pending'}'), text: (r) => '${r['approvalStatus'] ?? ''}'),
            TableCol('Expires', (r) => Text(day(mapOf(r['expiration'])['expirationDate'])), text: (r) => day(mapOf(r['expiration'])['expirationDate'])),
          ],
          rowActions: [
            RowAction('Open batch', Icons.open_in_new, (r) => milkLinkGo(context, '/app/batches/${r['_id']}')),
            // Same QR label as the batch details page; the row already holds the batch.
            if (canPrintBatchLabel(widget.auth.user!))
              RowAction('Print batch label', Icons.print_outlined,
                  (r) => printBatchLabel(context, widget.auth.api, '${r['_id']}', batch: r)),
          ],
        ),
      ],
    );
  }
}

// ============================================================ new batch

/// Staff build a batch by selecting whole donation records in Stage B (donor
/// screening confirmed, not in any batch). Nothing is combined automatically,
/// and no donation is split. Donations already in a batch are listed apart.
/// The server re-checks each donation and computes the total itself.
class BatchCreatePage extends StatefulWidget {
  const BatchCreatePage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchCreatePage> createState() => _BatchCreatePageState();
}

class _BatchCreatePageState extends State<BatchCreatePage> {
  List<Map<String, dynamic>> _available = [];
  List<Map<String, dynamic>> _assigned = [];
  num? _maxMl;
  final Set<String> _selected = {};
  final _notes = TextEditingController();
  final _search = TextEditingController();
  bool _loading = true;
  bool _saving = false;
  bool _showAssigned = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final q = _search.text.trim();
      final results = await Future.wait([
        widget.auth.api.get('/batches/eligible-donations', query: {if (q.isNotEmpty) 'q': q}),
        widget.auth.api.get('/batches/eligible-donations', query: {'assigned': 'true', if (q.isNotEmpty) 'q': q}),
      ]);
      final free = mapOf(results[0].data);
      if (mounted) {
        setState(() {
          _available = asMaps(free['items']);
          _maxMl = free['maxBatchVolumeMl'] as num?;
          _assigned = asMaps(mapOf(results[1].data)['items']);
          _selected.retainWhere((id) => _available.any((d) => '${d['_id']}' == id));
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Map<String, dynamic>> get _chosen => _available.where((d) => _selected.contains('${d['_id']}')).toList();

  Future<void> _save() async {
    final chosen = _chosen;
    final errors = batchSelectionErrors(chosen, maxMl: _maxMl);
    if (errors.isNotEmpty) {
      setState(() => _error = errors.join('\n'));
      return;
    }
    final total = batchSelectionTotalMl(chosen);
    final donors = batchSelectionDonors(chosen);
    final ok = await confirmDialog(context,
        title: 'Create batch?',
        message: '${chosen.length} donation(s) from ${donors.length} donor(s), ${formatMl(total)} in total. '
            'Each donation goes into this batch whole and cannot be added to another batch. '
            'Confirm the selection meets the Human Milk Bank pooling procedure.',
        confirm: 'Create');
    if (!ok) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.post('/batches', body: {
        'donationIds': [for (final d in chosen) d['_id']],
        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      });
      if (mounted) milkLinkGo(context, '/app/batches/${mapOf(r.data)['_id']}');
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
      await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Widget _donationTile(Map<String, dynamic> d, {required bool selectable}) {
    final id = '${d['_id']}';
    final subtitle = Text([
      donorReferenceText(d['donor']),
      'collected ${day(d['collectionDate'])}',
      '${d['facility'] ?? ''} / ${d['storageUnit'] ?? ''}',
      milkStageLabel(d['milkStage']),
      if (!selectable && d['batch'] is Map) 'in ${d['batch']['batchNumber']}',
    ].join(' · '));
    final title = Text('${d['donationCode']} · ${donationVolumeText(d)}');
    if (!selectable) return ListTile(dense: true, leading: const Icon(Icons.lock_outline, size: 18), title: title, subtitle: subtitle);
    return CheckboxListTile(
      dense: true,
      value: _selected.contains(id),
      onChanged: d['eligible'] == false ? null : (v) => setState(() => v == true ? _selected.add(id) : _selected.remove(id)),
      title: title,
      subtitle: subtitle,
    );
  }

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    final total = batchSelectionTotalMl(chosen);
    final donors = batchSelectionDonors(chosen);
    final problems = batchSelectionErrors(chosen, maxMl: _maxMl);

    final milkPanel = Panel(
      title: 'Unassigned donations in Stage B (${_available.length})',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _search,
          decoration: InputDecoration(
            labelText: 'Search donation reference',
            suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _load),
          ),
          onSubmitted: (_) => _load(),
        ),
        if (_loading) const LinearProgressIndicator(),
        if (!_loading && _available.isEmpty) const EmptyState('No Stage B donation is waiting for a batch.'),
        for (final d in _available) _donationTile(d, selectable: true),
        const Divider(),
        SwitchListTile(
          dense: true,
          value: _showAssigned,
          onChanged: (v) => setState(() => _showAssigned = v),
          title: Text('Show donations already assigned to batches (${_assigned.length})'),
        ),
        if (_showAssigned) for (final d in _assigned) _donationTile(d, selectable: false),
      ]),
    );

    final summaryPanel = Panel(
      title: 'Selected · ${formatMl(total)}',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (chosen.isEmpty) const Text('Select donation records on the left. Each donation goes into the batch whole.'),
        for (final d in chosen)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            title: Text('${d['donationCode']} · ${donationVolumeText(d)}'),
            subtitle: Text('${donorReferenceText(d['donor'])} · ${milkStageLabel(d['milkStage'])}'),
            trailing: IconButton(tooltip: 'Remove', icon: const Icon(Icons.close), onPressed: () => setState(() => _selected.remove('${d['_id']}'))),
          ),
        if (chosen.isNotEmpty) ...[
          const Divider(),
          Text('${chosen.length} donation(s) · ${donors.length} donor(s): ${donors.join(', ')}'),
          Text('Total batch volume: ${formatMl(total)} (calculated by the server on save)'),
        ],
        if (chosen.isNotEmpty && problems.isNotEmpty) ...[const SizedBox(height: 8), ErrorBanner(problems.join('\n'))],
        const SizedBox(height: 8),
        TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
      ]),
    );

    return PortalPage(
      title: 'New Batch',
      subtitle: 'Select whole donation records in Stage B (donor screening confirmed, not in a batch). '
          'Pooling follows the Human Milk Bank procedure${_maxMl == null ? '' : '; at most ${formatMl(_maxMl!)} per batch'}.',
      actions: [
        OutlinedButton(onPressed: () => milkLinkGo(context, Modules.batches.path), child: const Text('Cancel')),
        FilledButton.icon(
          onPressed: chosen.isEmpty || problems.isNotEmpty || _saving ? null : _save,
          icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
          label: const Text('Create batch'),
        ),
      ],
      children: [
        if (_error != null) ...[ErrorBanner(_error!), gap],
        PanelRow(children: [milkPanel, summaryPanel]),
      ],
    );
  }
}

// ============================================================ batch detail

/// One batch: donations, donors, processing records, dispensing and history,
/// with the next step the user may record.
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
                  final ok = await confirmDialog(context, title: 'Delete draft?', message: 'Its donations stay in Stage B and can be selected into another batch.', confirm: 'Delete');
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
      if (status == 'Pasteurization' && past) step('Pasteurization', 'pasteurization', ['Completed', 'Failed'], 'status', needsUnit: true),
      if (status == 'PostPasteurizationTesting' && lab) step('Post-pasteurization test', 'post-pasteurization', ['Passed', 'Failed'], 'result'),
      if (status == 'Cooling' && past) step('Cooling', 'cooling', ['Completed', 'Failed'], 'status'),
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
        final canDonor = widget.auth.user!.canDo('donors', 'view');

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
          subtitle: '${b['donationCount'] ?? asMaps(b['donations']).length} donation(s) · ${asMaps(b['donors']).length} donor(s) · ${ml(b['totalVolumeMl'])}',
          status: _stage(status),
          onBack: () => milkLinkGo(context, Modules.batches.path),
          actions: actions,
          main: [
            if (_busy) const LinearProgressIndicator(),
            if (actions.isEmpty && status != 'Approved' && status != 'Rejected') const InfoBanner('Waiting for the next stage by authorized staff.'),
            // Traceability: every donation in the batch and the mother behind it.
            Panel(
              title: 'Donations in this batch (${asMaps(b['donations']).length})',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Donation')),
                    DataColumn(label: Text('Donor')),
                    DataColumn(label: Text('Collected')),
                    DataColumn(label: Text('Volume'), numeric: true),
                    DataColumn(label: Text('Stage')),
                    DataColumn(label: Text('State')),
                  ],
                  rows: [
                    for (final d in asMaps(b['donations']))
                      DataRow(
                        onSelectChanged: (_) => milkLinkGo(context, '${Modules.donations.path}/${d['_id'] ?? d['id']}'),
                        cells: [
                          DataCell(Text('${d['donationCode']}')),
                          DataCell(Text(donorReferenceText(d['donor']))),
                          DataCell(Text(day(d['collectionDate']))),
                          DataCell(Text(donationVolumeText(d))),
                          DataCell(Text(milkStageLabel(d['milkStage']))),
                          DataCell(StatusBadge(inventoryStateLabel(d['inventoryState']))),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            Panel(
              title: 'Donors in this batch (${asMaps(b['donors']).length})',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final dn in asMaps(b['donors']))
                    ActionChip(
                      avatar: const Icon(Icons.badge_outlined, size: 16),
                      label: Text(donorReferenceText(dn)),
                      onPressed: canDonor
                          ? () => showDialog<void>(
                                context: context,
                                builder: (_) => AlertDialog(
                                  // Fixed width: AlertDialog measures its content's intrinsic width.
                                  content: SizedBox(
                                      width: 460, child: DonorIdCard(api: _api, donorId: '${dn['_id']}', canViewPersonal: canDonor)),
                                  actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
                                ),
                              )
                          : null,
                    ),
                ]),
              ]),
            ),
            Panel(
              title: 'Dispensing',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FieldList([
                  ('Total volume', ml(b['totalVolumeMl'])),
                  ('Available for dispensing', ml(b['availableVolumeMl'])),
                  ('Reserved', ml(b['reservedVolumeMl'])),
                  ('Dispensed', ml(b['dispensedVolumeMl'])),
                  if (((b['discardedVolumeMl'] as num?) ?? 0) > 0) ('Discarded', ml(b['discardedVolumeMl'])),
                ]),
                for (final r in asMaps(b['dispensingRecords']))
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text('${r['requestNumber']} · ${ml(r['quantityMl'])}'),
                    subtitle: Text([
                      requestLabel(r['status']),
                      if (r['dispensedAt'] != null) 'dispensed ${day(r['dispensedAt'])}',
                      if (r['handedOverAt'] != null) 'handed over ${day(r['handedOverAt'])}',
                    ].join(' · ')),
                  ),
              ]),
            ),
            Panel(
              title: 'Details',
              child: FieldList([
                ('Created', when(b['createdAt'])),
                ('Created by', '${mapOf(b['createdBy'])['fullName'] ?? '—'}'),
                ('Collection dates', '${day(b['collectionDateFrom'])} – ${day(b['collectionDateTo'])}'),
                ('Total volume (from donations)', ml(b['totalVolumeMl'])),
                if (b['storageUnit'] != null) ('Pasteurized fridge', '${b['facility'] ?? ''} / ${b['storageUnit']}'),
                ('Lab verification', '${b['labStatus'] ?? 'Pending'}'),
                ('Final approval', '${b['approvalStatus'] ?? 'Pending'}'),
                ('Assigned staff', asMaps(b['assignedStaff']).map((s) => '${s['fullName']}').join(', ')),
                ('Inventory stage', b['stage'] == null ? 'Out of stock (rejected)' : milkStageLabel(b['stage'])),
                if (mapOf(b['expiration'])['shelfLifeMonths'] != null) ('Shelf life', '${mapOf(b['expiration'])['shelfLifeMonths']} month(s)'),
                if (mapOf(b['expiration'])['expirationDate'] != null) ('Expires', day(mapOf(b['expiration'])['expirationDate'])),
                if (b['shelfLife'] != null) ('Remaining shelf life', shelfLifeText(mapOf(b['shelfLife']))),
                ('Notes', b['notes']?.toString()),
              ]),
            ),
          ],
          side: [
            // Permanent batch QR code (random token set at creation). Staff who
            // handle batches or storage may print a label for the containers.
            Panel(
              title: 'Batch QR code',
              child: Center(
                child: BatchQrCard(
                  api: _api,
                  batch: b,
                  canPrint: canPrintBatchLabel(widget.auth.user!),
                ),
              ),
            ),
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
  /// Shelf life in months from the milk bank's approved storage policy. Blank uses
  /// the configured policy (server enforces that one of these exists).
  final _shelfMonths = TextEditingController();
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
      widget.api.get('/storage-units', query: {'storageType': 'Pasteurized'}).then((r) {
        if (mounted) setState(() => _units = asMaps(r.data));
      }).catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    _shelfMonths.dispose();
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
    if (widget.approval && _positive && _shelfMonths.text.trim().isNotEmpty) {
      final m = int.tryParse(_shelfMonths.text.trim());
      if (m == null || m < 1 || m > 120) return false;
    }
    if (widget.approval && !_positive && _notes.text.trim().isEmpty) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final units = _units;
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
                decoration: const InputDecoration(
                    labelText: 'Pasteurized fridge for the batch',
                    helperText: 'The batch and its donations move here in Stage C (awaiting culturing results).'),
                items: [
                  for (final u in units)
                    DropdownMenuItem(
                        value: '${u['_id']}',
                        child: Text('${u['code']} · ${u['name']} (remaining ${u['remainingMl'] == null ? '—' : ml(u['remainingMl'])})')),
                ],
                onChanged: (v) => setState(() => _unitId = v),
              ),
            if (widget.approval && _positive)
              TextField(
                controller: _shelfMonths,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: 'Shelf life (months, from the approved storage policy)',
                  helperText: 'Counted from pasteurization. Leave blank to use the configured policy or a date below.',
                ),
                onChanged: (_) => setState(() {}),
              ),
            if (widget.approval && _positive && _shelfMonths.text.trim().isEmpty)
              OutlinedButton.icon(
                icon: const Icon(Icons.event),
                label: Text(_expires == null ? 'Or set an exact expiration date' : 'Expires ${formatDate(_expires)}'),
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
                    if (widget.approval && _positive && _shelfMonths.text.trim().isNotEmpty)
                      'shelfLifeMonths': int.parse(_shelfMonths.text.trim()),
                    if (widget.approval && _positive && _shelfMonths.text.trim().isEmpty && _expires != null)
                      'expirationDate': DateTime(_expires!.year, _expires!.month, _expires!.day, 23, 59).toUtc().toIso8601String(),
                  })
              : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
