import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import '../staff/profile_scan_mobile.dart';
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
        header: [
          // Batch QR scanning (the server checks batches:view on every scan).
          Inset(OutlinedButton.icon(
            style: wideOutlined,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScanMobile(auth: widget.auth))),
            icon: const Icon(Icons.qr_code_scanner),
            label: const Text('Scan a batch QR code'),
          )),
        ],
        searchHint: 'Batch number or donation reference',
        emptyMessage: 'No batches match.',
        filters: [
          MobileFilter('status', 'Processing', batchViewStatuses[widget.view]!.$1, labels: batchStatusLabels),
          const MobileFilter('stage', 'Stage', milkStages, labels: milkStageLabels),
        ],
        sorts: const [MobileSort('createdAt', 'Newest first'), MobileSort('createdAt', 'Oldest first', ascending: true)],
        itemBuilder: (context, b) => RecordCard(
          title: '${b['batchNumber']}',
          status: batchStage(b['status']),
          lines: [
            (Icons.event, 'Created ${day(b['createdAt'])}${mapOf(b['createdBy'])['fullName'] == null ? '' : ' by ${mapOf(b['createdBy'])['fullName']}'}'),
            (Icons.water_drop_outlined, '${b['donationCount'] ?? '—'} donation(s) · ${ml(b['totalVolumeMl'])}'
                '${b['stage'] == null ? '' : ' · Stage ${milkStageLetters[b['stage']] ?? ''}'}'),
            if (((b['donorReferences'] as List?) ?? const []).isNotEmpty)
              (Icons.badge_outlined, 'Donors: ${(b['donorReferences'] as List).join(', ')}'),
          ],
          onTap: () => milkLinkGo(context, '/app/batches/${b['_id']}'),
          // Print shortcut, same label as the batch details page; the row already holds the batch.
          onActions: canPrintBatchLabel(widget.auth.user!) ? () => _batchActions(b) : null,
        ),
      ),
    );
  }

  void _batchActions(Map<String, dynamic> batch) {
    final id = '${batch['_id']}';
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
              milkLinkGo(context, '/app/batches/$id');
            },
          ),
          ListTile(
            leading: const Icon(Icons.print_outlined),
            title: const Text('Print batch label'),
            onTap: () {
              Navigator.pop(sheet);
              printBatchLabel(context, widget.auth.api, id, batch: batch);
            },
          ),
        ]),
      ),
    );
  }
}

// ============================================================ new batch

/// Staff select whole Stage B donation records for a new batch. Nothing is
/// combined automatically; the server recomputes the total and claims every
/// donation atomically so none can join two batches.
class BatchCreateMobile extends StatefulWidget {
  const BatchCreateMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<BatchCreateMobile> createState() => _BatchCreateMobileState();
}

class _BatchCreateMobileState extends State<BatchCreateMobile> {
  List<Map<String, dynamic>> _available = [];
  List<Map<String, dynamic>> _assigned = [];
  num? _maxMl;
  final Set<String> _selected = {};
  final _notes = TextEditingController();
  final _search = TextEditingController();
  bool _showAssigned = false;
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final q = _search.text.trim();
      final free = mapOf((await widget.auth.api.get('/batches/eligible-donations', query: {if (q.isNotEmpty) 'q': q})).data);
      final taken = mapOf((await widget.auth.api.get('/batches/eligible-donations', query: {'assigned': 'true', if (q.isNotEmpty) 'q': q})).data);
      if (!mounted) return;
      setState(() {
        _available = asMaps(free['items']);
        _assigned = asMaps(taken['items']);
        _maxMl = free['maxBatchVolumeMl'] as num?;
        _selected.retainWhere((id) => _available.any((d) => '${d['_id']}' == id));
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _notes.dispose();
    _search.dispose();
    super.dispose();
  }

  List<Map<String, dynamic>> get _chosen => _available.where((d) => _selected.contains('${d['_id']}')).toList();

  Future<void> _save() async {
    final chosen = _chosen;
    final errors = batchSelectionErrors(chosen, maxMl: _maxMl);
    if (errors.isNotEmpty) return setState(() => _error = errors.join('\n'));
    final ok = await showConfirmSheet(context,
        title: 'Create batch?',
        message: '${chosen.length} donation(s) from ${batchSelectionDonors(chosen).length} donor(s), '
            '${formatMl(batchSelectionTotalMl(chosen))}. Confirm the selection follows the milk bank\'s approved pooling procedure. '
            'Membership cannot be changed once processing starts.',
        confirm: 'Create');
    if (!ok || !mounted) return;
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

  @override
  Widget build(BuildContext context) {
    final chosen = _chosen;
    final problems = chosen.isEmpty ? const <String>[] : batchSelectionErrors(chosen, maxMl: _maxMl);
    final donors = batchSelectionDonors(chosen);
    return ListView(padding: const EdgeInsets.only(bottom: 32), children: [
      Inset(Text('Stage B donations of Qualified donors that are not in a batch. Each donation goes whole into one batch.'
          '${_maxMl == null ? '' : ' Approved maximum: ${formatMl(_maxMl)} per batch.'}')),
      if (_error != null) Inset(ErrorBanner(_error!)),
      SectionCard(
        title: 'Selected · ${chosen.length} donation(s) · ${formatMl(batchSelectionTotalMl(chosen))}',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (chosen.isEmpty) const Text('Tick donations below to add them.'),
          for (final d in chosen) Text('• ${d['donationCode']} · ${donorReferenceText(d['donor'])} · ${donationVolumeText(d)}'),
          if (donors.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text('Donors: ${donors.map(donorReferenceText).join('; ')}', style: Theme.of(context).textTheme.bodySmall),
          ],
          for (final p in problems) Text(p, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          FilledButton.icon(
            style: wideButton,
            onPressed: chosen.isEmpty || problems.isNotEmpty || _saving ? null : _save,
            icon: const Icon(Icons.save),
            label: Text(_saving ? 'Creating…' : 'Create batch'),
          ),
        ]),
      ),
      Inset(TextField(
        controller: _search,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: 'Search donation or donor reference',
          suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _load),
        ),
        onSubmitted: (_) => _load(),
      )),
      SectionCard(
        title: 'Eligible donations (${_available.length})',
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_loading) const LinearProgressIndicator(),
          if (!_loading && _available.isEmpty) const EmptyState('No unassigned Stage B donations.'),
          for (final d in _available)
            CheckboxListTile(
              contentPadding: EdgeInsets.zero,
              value: _selected.contains('${d['_id']}'),
              onChanged: d['eligible'] == false
                  ? null
                  : (v) => setState(() => v == true ? _selected.add('${d['_id']}') : _selected.remove('${d['_id']}')),
              title: Text('${d['donationCode']} · ${donationVolumeText(d)}'),
              subtitle: Text([
                donorReferenceText(d['donor']),
                'collected ${day(d['collectionDate'])}',
                milkStageLabel(d['milkStage']),
                if (d['problem'] != null) '${d['problem']}',
              ].join(' · ')),
            ),
        ]),
      ),
      SwitchListTile(
        title: const Text('Show donations already in a batch'),
        value: _showAssigned,
        onChanged: (v) => setState(() => _showAssigned = v),
      ),
      if (_showAssigned)
        SectionCard(
          title: 'Already assigned (${_assigned.length})',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final d in _assigned)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.lock_outline),
                title: Text('${d['donationCode']} · ${donationVolumeText(d)}'),
                subtitle: Text('${donorReferenceText(d['donor'])} · batch ${mapOf(d['batch'])['batchNumber'] ?? '—'}'),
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
    // Completing pasteurization moves the batch to its Pasteurized fridge (Stage C).
    'Pasteurization' when past => ('Pasteurization', 'pasteurization', ['Completed', 'Failed'], 'status', true, false),
    'PostPasteurizationTesting' when lab => ('Post-pasteurization test', 'post-pasteurization', ['Passed', 'Failed'], 'result', false, false),
    'Cooling' when past => ('Cooling', 'cooling', ['Completed', 'Failed'], 'status', false, false),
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
    final ok = await showConfirmSheet(context,
        title: 'Delete draft?', message: 'Its donations stay in Stage B and can be selected into another batch.', confirm: 'Delete', destructive: true);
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
        final canDonor = u.canDo('donors', 'view');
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
            message: '${b['donationCount'] ?? asMaps(b['donations']).length} donation(s) · ${asMaps(b['donors']).length} donor(s) · '
                '${ml(b['totalVolumeMl'])} · created ${when(b['createdAt'])}'
                '${b['stage'] == null ? '' : '\n${milkStageLabel(b['stage'])}'}'
                '${mapOf(b['expiration'])['expirationDate'] == null ? '' : '\nExpires ${day(mapOf(b['expiration'])['expirationDate'])} · ${shelfLifeText(b['shelfLife'])}'}',
          ),
          // The batch's permanent QR code (random token; set when the batch was created).
          Inset(BatchQrCard(
            api: _api,
            batchId: widget.id,
            batch: b,
            // Same rule as the website: staff who handle batches or storage.
            canPrint: canPrintBatchLabel(widget.auth.user!),
          )),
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
          // Traceability: every donation and the mother behind it.
          SectionCard(
            title: 'Donations (${asMaps(b['donations']).length})',
            child: Column(children: [
              for (final d in asMaps(b['donations']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.water_drop_outlined),
                  title: Text('${d['donationCode']} · ${donationVolumeText(d)}'),
                  subtitle: Text('${donorReferenceText(d['donor'])} · collected ${day(d['collectionDate'])} · ${milkStageLabel(d['milkStage'])}'),
                  trailing: StatusBadge(inventoryStateLabel(d['inventoryState'])),
                  onTap: () => milkLinkGo(context, '/app/donations/${d['_id'] ?? d['id']}'),
                ),
            ]),
          ),
          SectionCard(
            title: 'Donors (${asMaps(b['donors']).length})',
            child: Column(children: [
              for (final dn in asMaps(b['donors']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.badge_outlined),
                  title: Text(donorReferenceText(dn)),
                  trailing: canDonor ? const Icon(Icons.chevron_right) : null,
                  onTap: canDonor
                      ? () => Navigator.of(context).push(MaterialPageRoute(
                            builder: (_) => Scaffold(
                              appBar: AppBar(title: Text('${dn['donorCode']}')),
                              body: ListView(padding: const EdgeInsets.all(16), children: [
                                DonorIdCard(api: _api, donorId: '${dn['_id']}', canViewPersonal: canDonor),
                              ]),
                            ),
                          ))
                      : null,
                ),
            ]),
          ),
          SectionCard(
            title: 'Dispensing',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FactList([
                ('Available', ml(b['availableVolumeMl'])),
                ('Reserved', ml(b['reservedVolumeMl'])),
                ('Dispensed', ml(b['dispensedVolumeMl'])),
                if (((b['discardedVolumeMl'] as num?) ?? 0) > 0) ('Discarded', ml(b['discardedVolumeMl'])),
              ]),
              for (final r in asMaps(b['dispensingRecords']))
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text('${r['requestNumber']} · ${ml(r['quantityMl'])}'),
                  subtitle: Text([requestLabel(r['status']), if (r['dispensedAt'] != null) 'dispensed ${day(r['dispensedAt'])}'].join(' · ')),
                ),
            ]),
          ),
          SectionCard(
            title: 'Details',
            child: FactList([
              ('Lab verification', '${b['labStatus'] ?? 'Pending'}'),
              ('Final approval', '${b['approvalStatus'] ?? 'Pending'}'),
              if (b['storageUnit'] != null) ('Pasteurized fridge', '${b['facility'] ?? ''} / ${b['storageUnit']}'),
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
  /// Shelf life in months from the approved storage policy. Blank uses the
  /// configured policy (the server enforces that one of these exists).
  final _shelfMonths = TextEditingController();
  final List<LabTestEntry> _tests = [LabTestEntry()];
  final _machine = TextEditingController();
  final _temp = TextEditingController();
  final _hold = TextEditingController();

  bool get _lab => widget.field == 'result';
  /// Only the pasteurization step asks for the Pasteurized fridge.
  bool get _pasteurizer => widget.field == 'status' && widget.needsUnit;

  String? get _stepError {
    if (_lab) return labStepError(_outcome, _tests);
    if (_pasteurizer) return pasteurizationError(_outcome, machine: _machine.text, temperature: _temp.text, hold: _hold.text);
    return null;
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
            api: widget.api,
            value: _unitId,
            storageType: 'Pasteurized',
            label: 'Pasteurized fridge for the batch (Stage C)',
            onChanged: (v) => setState(() => _unitId = v)),
      if (widget.approval && _positive)
        TextField(
          controller: _shelfMonths,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Shelf life (months, approved storage policy)',
            helperText: 'Counted from pasteurization. Blank: configured policy or a date below.',
          ),
          onChanged: (_) => setState(() {}),
        ),
      if (widget.approval && _positive && _shelfMonths.text.trim().isEmpty)
        OutlinedButton.icon(
          style: wideOutlined,
          icon: const Icon(Icons.event),
          label: Text(_expires == null ? 'Or set an exact expiration date' : 'Expires ${formatDate(_expires)}'),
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
                  if (widget.approval && _positive && _shelfMonths.text.trim().isNotEmpty) 'shelfLifeMonths': int.parse(_shelfMonths.text.trim()),
                  if (widget.approval && _positive && _shelfMonths.text.trim().isEmpty && _expires != null) 'expirationDate': DateTime(_expires!.year, _expires!.month, _expires!.day, 23, 59).toUtc().toIso8601String(),
                })
            : null,
        child: const Text('Save'),
      ),
    ]);
  }
}
