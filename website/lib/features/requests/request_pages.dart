import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

const documentKinds = requestDocumentKinds;

String _days(dynamic n) => n == null ? '—' : '$n day${n == 1 ? '' : 's'}';

TableCol _statusCol() => TableCol('Status', (r) => StatusBadge(requestLabel(r['status'])), sortKey: 'status', text: (r) => requestLabel(r['status']));

// ============================================================ staff tables

/// Which slice of requests a staff table shows.
enum RequestView { active, history, dispensing }

const _viewStatuses = <RequestView, List<String>>{
  RequestView.active: ['Pending', 'Reserved'],
  RequestView.history: ['Done', 'Canceled'],
  RequestView.dispensing: ['Reserved', 'Done'],
};

class RequestsPage extends StatefulWidget {
  const RequestsPage({super.key, required this.auth, this.view = RequestView.active, this.status});
  final AuthController auth;
  final RequestView view;
  final String? status;

  @override
  State<RequestsPage> createState() => _RequestsPageState();
}

class _RequestsPageState extends State<RequestsPage> {
  late final PagedQuery _q = PagedQuery(
    api: widget.auth.api,
    path: '/requests',
    sortKey: 'requestDate',
    filters: {
      if (widget.status != null) 'status': widget.status!,
      if (widget.status == null && widget.view == RequestView.history) 'status': 'Done',
      if (widget.status == null && widget.view == RequestView.dispensing) 'status': 'Reserved',
    },
  )..load();
  num? _available;
  DateTimeRange? _range;

  @override
  void initState() {
    super.initState();
    if (widget.auth.user!.can(['requests.manage', 'inventory.manage', 'delivery.manage'])) {
      widget.auth.api.get('/requests/stock').then((r) {
        if (mounted) setState(() => _available = mapOf(r.data)['availableMl'] as num?);
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final now = DateTime.now();
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: now, initialDateRange: _range);
    if (r == null) return;
    setState(() => _range = r);
    _q.setFilter('from', DateTime(r.start.year, r.start.month, r.start.day).toUtc().toIso8601String());
    _q.setFilter('to', DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59).toUtc().toIso8601String());
  }

  String get _title => switch (widget.view) {
        RequestView.active => 'Milk Requests',
        RequestView.history => 'Request History',
        RequestView.dispensing => 'Dispensing and Distribution',
      };

  String get _subtitle => switch (widget.view) {
        RequestView.active => 'Pending requests to review and reserve, and reserved requests to dispense.',
        RequestView.history => 'Done and canceled requests.',
        RequestView.dispensing => 'Reserved requests to dispense and hand over, and completed hand-overs.',
      };

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: _title,
      subtitle: _subtitle,
      children: [
        if (_available != null && widget.view != RequestView.history)
          InfoBanner('Released milk available for reservation: ${formatMl(_available)}', icon: Icons.local_drink_outlined),
        FilterToolbar(
          query: _q,
          searchHint: 'Request number, recipient or child',
          filters: [
            FilterOption('status', 'Status', _viewStatuses[widget.view]!, labels: requestStatusLabels),
            const FilterOption('requestType', 'Request type', ['Inpatient', 'Outpatient']),
          ],
          actions: [
            SizedBox(
              width: 200,
              child: TextField(
                decoration: const InputDecoration(isDense: true, labelText: 'Facility', prefixIcon: Icon(Icons.local_hospital_outlined)),
                onSubmitted: (v) => _q.setFilter('facility', v.trim()),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _pickRange,
              icon: const Icon(Icons.date_range),
              label: Text(_range == null ? 'Request date' : '${formatDate(_range!.start)} to ${formatDate(_range!.end)}'),
            ),
            if (_range != null)
              IconButton(
                tooltip: 'Clear dates',
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() => _range = null);
                  _q.setFilter('from', null);
                  _q.setFilter('to', null);
                },
              ),
          ],
        ),
        PortalTable(
          query: _q,
          onRowTap: (r) => milkLinkGo(context, '/app/requests/${r['_id']}'),
          columns: [
            TableCol.field('Request ID', 'requestNumber', sortKey: 'requestNumber'),
            TableCol.field('Recipient', 'recipientName', sortKey: 'recipientName', flex: 2),
            TableCol.field('Child', 'childName', sortKey: 'childName', flex: 2),
            TableCol('Request date', (r) => Text(day(r['requestDate'])), sortKey: 'requestDate', text: (r) => day(r['requestDate'])),
            TableCol('Requested / day', (r) => Text(ml(r['dailyVolumeMl'])), sortKey: 'dailyVolumeMl', numeric: true,
                text: (r) => ml(r['dailyVolumeMl'])),
            TableCol('Duration', (r) => Text(_days(r['durationDays'])), sortKey: 'durationDays', numeric: true, text: (r) => _days(r['durationDays'])),
            TableCol('Total volume', (r) => Text(ml(r['requestedQuantityMl'])), sortKey: 'requestedQuantityMl', numeric: true,
                text: (r) => ml(r['requestedQuantityMl'])),
            _statusCol(),
          ],
          rowActions: [
            RowAction('Open', Icons.open_in_new, (r) => milkLinkGo(context, '/app/requests/${r['_id']}')),
            if (canPrintBatchLabel(widget.auth.user!))
              RowAction('Print batch label', Icons.print_outlined, _printLabel, visible: (r) => _batchesOf(r).isNotEmpty),
          ],
        ),
      ],
    );
  }

  /// Batch id to batch number for the request's reserved batches.
  static Map<String, dynamic> _batchesOf(RecordRow r) => {
        for (final a in asMaps(r['allocations']))
          if (a['batch'] != null) '${a['batch'] is Map ? (a['batch']['_id'] ?? a['batch']['id']) : a['batch']}': a['batchNumber'],
      };

  /// Same label as the batch details page. A request can draw on several
  /// batches, so staff pick which label to print.
  Future<void> _printLabel(RecordRow r) async {
    final batches = _batchesOf(r);
    var id = batches.keys.first;
    if (batches.length > 1) {
      final picked = await showDialog<String>(
        context: context,
        builder: (dialog) => SimpleDialog(
          title: const Text('Print which batch label?'),
          children: [
            for (final e in batches.entries)
              SimpleDialogOption(onPressed: () => Navigator.pop(dialog, e.key), child: Text('${e.value ?? e.key}')),
          ],
        ),
      );
      if (picked == null || !mounted) return;
      id = picked;
    }
    // ignore: use_build_context_synchronously
    printBatchLabel(context, widget.auth.api, id);
  }
}

// ============================================================ recipient lists

/// Recipient's own requests.
/// Without [history]: Track My Request, the open request with its timeline,
/// staff remarks and last update. With [history]: every request, filterable.
class MyRequestsPage extends StatefulWidget {
  const MyRequestsPage({super.key, required this.auth, this.history = false});
  final AuthController auth;
  final bool history;

  @override
  State<MyRequestsPage> createState() => _MyRequestsPageState();
}

class _MyRequestsPageState extends State<MyRequestsPage> {
  DateTimeRange? _range;

  // History lists every request; the date range is applied in memory.
  LocalQuery? _history;
  LocalQuery get _q => _history!;

  @override
  void initState() {
    super.initState();
    if (widget.history) {
      _history = LocalQuery(
        api: widget.auth.api,
        path: '/requests/mine',
        searchKeys: const ['requestNumber', 'facility', 'requestType'],
        sortKey: 'requestDate',
        keep: (r) => inDateRange(r['requestDate'], _range?.start, _range?.end),
      )..load();
    }
  }

  @override
  void dispose() {
    _history?.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDateRange: _range);
    if (r == null) return;
    setState(() => _range = r);
    await _q.load();
  }

  @override
  Widget build(BuildContext context) => widget.history ? _historyPage(context) : _trackPage(context);

  // ---------------------------------------------------------------- track

  Widget _trackPage(BuildContext context) {
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => asMaps((await widget.auth.api.get('/requests/mine')).data),
      builder: (context, all, reload) {
        final open = all.where((r) => !closedRequestStatuses.contains(r['status'])).toList();
        final latestClosed = all.where((r) => closedRequestStatuses.contains(r['status'])).firstOrNull;
        return PortalPage(
          title: 'Track My Request',
          subtitle: 'Follow your request from submission to release. You can have one open request at a time.',
          actions: [
            OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
          ],
          children: [
            if (open.isEmpty) ...[
              MemberCard(
                child: Column(children: [
                  const EmptyState('You have no open request.', icon: Icons.track_changes_outlined),
                  FilledButton.icon(
                    onPressed: () => milkLinkGo(context, Modules.requestMilk.path),
                    icon: const Icon(Icons.add),
                    label: const Text('Request donor milk'),
                  ),
                ]),
              ),
              if (latestClosed != null) ...[
                const SizedBox(height: MilkLinkSpacing.xl),
                Text('Your latest request',
                    style: Theme.of(context).textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                const SizedBox(height: MilkLinkSpacing.md),
                _tracker(context, latestClosed),
              ],
            ] else
              for (final r in open) ...[_tracker(context, r), const SizedBox(height: MilkLinkSpacing.xl)],
          ],
        );
      },
    );
  }

  /// One request as a tracking view: a status summary card with a step
  /// progress bar and key figures, then the dated timeline beside staff remarks.
  Widget _tracker(BuildContext context, Map<String, dynamic> r) {
    final theme = Theme.of(context);
    final remarks = requestRemarks(r);
    final steps = requestTimeline(r);
    final done = steps.where((s) => s.done).length;
    final failed = steps.any((s) => s.failed);
    final current = steps.where((s) => s.current).firstOrNull ?? (steps.isEmpty ? null : steps.last);
    final fulfilled = requestFulfilledAt(r);
    Widget figure(IconData icon, String label, String value) => MemberCard(
          padding: const EdgeInsets.all(MilkLinkSpacing.md),
          child: Row(children: [
            CircleAvatar(radius: 20, backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12), child: Icon(icon, color: MilkLinkColors.primary, size: 20)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(value, style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                Text(label, style: theme.textTheme.bodySmall),
              ]),
            ),
          ]),
        );

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      // Status summary.
      MemberCard(
        color: failed ? MilkLinkColors.error.withValues(alpha: 0.05) : MilkLinkColors.paleBlue.withValues(alpha: 0.4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Request ${r['requestNumber']}', style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading)),
            StatusBadge(requestLabel(r['status'])),
          ]),
          const SizedBox(height: 8),
          Text(current?.label ?? requestLabel(r['status']),
              style: theme.textTheme.headlineSmall?.copyWith(color: failed ? MilkLinkColors.error : MilkLinkColors.heading, fontWeight: FontWeight.w800)),
          const SizedBox(height: 4),
          Text('Step $done of ${steps.length} · last update ${formatDateTime(requestLastUpdate(r))}', style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: steps.isEmpty ? 0 : done / steps.length,
              minHeight: 10,
              color: failed ? MilkLinkColors.error : MilkLinkColors.primary,
              backgroundColor: Colors.white,
              semanticsLabel: 'Request progress: step $done of ${steps.length}',
            ),
          ),
          if (r['status'] == 'Pending') ...[
            const SizedBox(height: 16),
            const InfoBanner('The Human Milk Bank is reviewing your request and checking available milk. You will be notified.',
                icon: Icons.hourglass_bottom),
          ],
          if (r['status'] == 'Reserved') ...[
            const SizedBox(height: 16),
            const InfoBanner('Milk is reserved for your child. You will sign on receipt when the milk is handed over.', icon: Icons.inventory_2_outlined),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => milkLinkGo(context, '/app/requests/${r['_id']}'),
            icon: const Icon(Icons.open_in_new),
            label: const Text('View full details'),
          ),
        ]),
      ),
      gap,
      // Key figures.
      MemberGrid(minWidth: 220, maxColumns: 4, gap: 16, children: [
        figure(Icons.event_note_outlined, 'Submitted', day(r['requestDate'])),
        figure(r['requestType'] == 'Inpatient' ? Icons.local_hospital_outlined : Icons.home_outlined, 'Request type', '${r['requestType'] ?? '—'}'),
        figure(Icons.local_drink_outlined, 'Total requested', '${ml(r['requestedQuantityMl'])} (${ml(r['dailyVolumeMl'])} × ${_days(r['durationDays'])})'),
        figure(fulfilled != null ? Icons.task_alt : Icons.inventory_2_outlined, fulfilled != null ? 'Received' : 'Reserved',
            fulfilled != null ? formatDate(fulfilled) : ml(mapOf(r['reservation'])['reservedQuantityMl'])),
      ]),
      gap,
      // Timeline beside staff remarks.
      PanelRow(flex: const [3, 2], minWidth: 380, children: [
        Panel(title: 'Status timeline', child: StatusTimeline(steps)),
        Panel(
          title: 'Messages from the milk bank',
          child: remarks.isEmpty
              ? const Row(children: [
                  Icon(Icons.forum_outlined, color: MilkLinkColors.primary),
                  SizedBox(width: 12),
                  Expanded(child: Text('No remarks from the Human Milk Bank yet. Instructions appear here.')),
                ])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (final m in remarks)
                    Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: MilkLinkColors.paleBlue.withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
                      ),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(m.text),
                        const SizedBox(height: 4),
                        Text('${requestLabel(m.status)} · ${formatDateTime(m.at)}', style: theme.textTheme.bodySmall),
                      ]),
                    ),
                ]),
        ),
      ]),
    ]);
  }

  // ---------------------------------------------------------------- history

  Widget _historyPage(BuildContext context) {
    return PortalPage(
      title: 'Request History',
      subtitle: 'All your milk requests, current and past.',
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Request ID, type or facility',
          filters: [
            FilterOption('status', 'Status', requestStatusLabels.keys.toList(), labels: requestStatusLabels),
            const FilterOption('requestType', 'Request type', ['Inpatient', 'Outpatient']),
          ],
          actions: [
            OutlinedButton.icon(
              onPressed: _pickRange,
              icon: const Icon(Icons.date_range),
              label: Text(_range == null ? 'Submission date' : '${formatDate(_range!.start)} to ${formatDate(_range!.end)}'),
            ),
            if (_range != null)
              IconButton(
                tooltip: 'Clear dates',
                icon: const Icon(Icons.close),
                onPressed: () {
                  setState(() => _range = null);
                  _q.load();
                },
              ),
            OutlinedButton.icon(onPressed: _q.refresh, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
          ],
        ),
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            if (_q.error != null) return ErrorBanner(_q.error!);
            if (_q.loading && _q.rows.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
            if (_q.rows.isEmpty) return const MemberCard(child: EmptyState('No requests match.', icon: Icons.local_drink_outlined));
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MemberGrid(minWidth: 320, children: [for (final r in _q.rows) RequestSummaryCard(request: r)]),
              if (_q.pages > 1)
                Row(mainAxisAlignment: MainAxisAlignment.end, children: [
                  Text('Page ${_q.page} of ${_q.pages}'),
                  IconButton(tooltip: 'Previous page', onPressed: _q.page > 1 ? () => _q.setPage(_q.page - 1) : null, icon: const Icon(Icons.chevron_left)),
                  IconButton(tooltip: 'Next page', onPressed: _q.page < _q.pages ? () => _q.setPage(_q.page + 1) : null, icon: const Icon(Icons.chevron_right)),
                ]),
            ]);
          },
        ),
      ],
    );
  }
}

/// A recipient's request as an activity card: status, quantities and a
/// progress bar through the request steps. Opens the full request.
class RequestSummaryCard extends StatelessWidget {
  const RequestSummaryCard({super.key, required this.request});
  final Map<String, dynamic> request;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final theme = Theme.of(context);
    final steps = requestTimeline(r);
    final done = steps.where((s) => s.done).length;
    final failed = steps.any((s) => s.failed);
    final fulfilled = requestFulfilledAt(r);
    return MemberCard(
      onTap: () => milkLinkGo(context, '/app/requests/${r['_id']}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12),
            child: Icon(r['requestType'] == 'Inpatient' ? Icons.local_hospital_outlined : Icons.home_outlined, color: MilkLinkColors.primary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${r['requestNumber']}', style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
              Text('${r['requestType']} · submitted ${day(r['requestDate'])}', style: theme.textTheme.bodySmall),
            ]),
          ),
          StatusBadge(requestLabel(r['status'])),
        ]),
        const SizedBox(height: 16),
        Wrap(spacing: 32, runSpacing: 8, children: [
          _figure(context, 'Total requested', ml(r['requestedQuantityMl'])),
          _figure(context, 'Reserved', ml(mapOf(r['reservation'])['reservedQuantityMl'])),
          if (fulfilled != null) _figure(context, 'Fulfilled', formatDate(fulfilled)),
        ]),
        const SizedBox(height: 16),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(
            value: steps.isEmpty ? 0 : done / steps.length,
            minHeight: 6,
            color: failed ? MilkLinkColors.error : MilkLinkColors.primary,
            backgroundColor: MilkLinkColors.paleBlue,
            semanticsLabel: 'Request progress: $done of ${steps.length} steps',
          ),
        ),
        const SizedBox(height: 6),
        Text('Last update ${formatDateTime(requestLastUpdate(r))}', style: theme.textTheme.bodySmall),
      ]),
    );
  }

  Widget _figure(BuildContext context, String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

// ============================================================ request donor milk (recipient)

/// Multi-column request form. The request is created first (with an
/// Idempotency-Key, so a retry never makes a second one), then each chosen
/// document is uploaded to Cloudinary through the backend.
class RequestMilkPage extends StatefulWidget {
  const RequestMilkPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<RequestMilkPage> createState() => _RequestMilkPageState();
}

class _PendingDoc {
  _PendingDoc(this.kind, this.file);
  final String kind;
  final UploadFile file;
  String state = 'Waiting'; // Waiting, Uploading, Uploaded, Failed
  String? error;
}

class _RequestMilkPageState extends State<RequestMilkPage> {
  final _form = GlobalKey<FormState>();
  final _key = uuidV4();
  String _type = 'Outpatient';
  final _qty = TextEditingController(); // daily volume (mL)
  final _daysCtl = TextEditingController();
  final _facility = TextEditingController();
  final _ward = TextEditingController();
  final _weight = TextEditingController();
  final _diagnosis = TextEditingController();
  final _notes = TextEditingController();
  final List<_PendingDoc> _docs = [];
  bool _submitting = false;
  String? _error;
  String? _createdId;
  bool _prefilled = false;

  /// Fills the form once from the recipient's assessment and approved registration.
  void _applyPrefill(Map<String, dynamic> p) {
    if (_prefilled || _createdId != null) return;
    _prefilled = true;
    if (p['requestType'] == 'Inpatient') _type = 'Inpatient';
    if (_facility.text.isEmpty && p['facility'] != null) _facility.text = '${p['facility']}';
  }

  @override
  void dispose() {
    for (final c in [_qty, _daysCtl, _facility, _ward, _weight, _diagnosis, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  ApiClient get _api => widget.auth.api;

  Future<void> _addDoc(String kind) async {
    final f = await pickDocument(context);
    if (f != null) setState(() => _docs.add(_PendingDoc(kind, f)));
  }

  Future<void> _uploadAll() async {
    for (final d in _docs.where((d) => d.state != 'Uploaded')) {
      setState(() => d.state = 'Uploading');
      try {
        await _api.multipart('/requests/$_createdId/documents', fields: {'kind': d.kind}, files: [d.file]);
        setState(() => d.state = 'Uploaded');
      } catch (e) {
        setState(() {
          d.state = 'Failed';
          d.error = errorText(e);
        });
      }
    }
  }

  Future<void> _submit() async {
    setState(() => _error = null);
    if (!_form.currentState!.validate()) return;
    final err = requestFormError(type: _type, daily: _qty.text, days: _daysCtl.text, facility: _facility.text, ward: _ward.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() => _submitting = true);
    try {
      if (_createdId == null) {
        final r = await _api.post('/requests', headers: {'Idempotency-Key': _key}, body: {
          'requestType': _type,
          'dailyVolumeMl': num.parse(_qty.text.trim()),
          'durationDays': int.parse(_daysCtl.text.trim()),
          if (_type == 'Inpatient') 'facility': _facility.text.trim(),
          if (_type == 'Inpatient') 'ward': _ward.text.trim(),
          if (num.tryParse(_weight.text.trim()) != null) 'weightKg': num.parse(_weight.text.trim()),
          if (_diagnosis.text.trim().isNotEmpty) 'diagnosis': _diagnosis.text.trim(),
          if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
        });
        _createdId = '${mapOf(r.data)['_id']}';
      }
      await _uploadAll();
      if (!mounted) return;
      if (_docs.any((d) => d.state == 'Failed')) {
        setState(() => _error = 'Your request was submitted, but some documents did not upload. Retry them below, or attach them later from the request page.');
      } else {
        showSnack(context, 'Request submitted. You will be notified of every update.');
        milkLinkGo(context, '/app/requests/$_createdId');
      }
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      // One call returns the recipient's record, assessment, open request and
      // released-milk availability; the server repeats every check on submit.
      load: () async => mapOf((await _api.get('/requests/eligibility')).data),
      builder: (context, el, _) {
        final rec = mapOf(el['recipient']);
        final open = el['openRequest'] is Map ? mapOf(el['openRequest']) : null;
        final a = mapOf(el['assessment']);
        final child = mapOf(rec['child']);
        final g = mapOf(rec['guardian']);
        final available = (el['availableMl'] as num?) ?? 0;
        final sufficient = el['sufficient'] == true;
        if (_createdId == null && open != null) {
          return PortalPage(title: 'Request Donor Milk', children: [
            _NoticeCard(
              icon: Icons.track_changes_outlined,
              color: MilkLinkColors.primary,
              title: 'You already have an open request',
              body: 'Request ${open['requestNumber']} is ${requestLabel(open['status']).toLowerCase()}. You can have one open request at a time.',
              actions: [FilledButton(onPressed: () => milkLinkGo(context, '/app/requests/${open['_id']}'), child: const Text('Track my request'))],
            ),
          ]);
        }
        if (_createdId == null && el['canRequest'] != true) {
          return PortalPage(title: 'Request Donor Milk', subtitle: 'Only registered recipients with a current assessment can request milk.', children: [
            _NoticeCard(
              icon: Icons.info_outline,
              color: MilkLinkColors.warning,
              title: 'You cannot request milk yet',
              body: [
                for (final reason in (el['reasons'] as List? ?? const [])) '• $reason.',
                'The Human Milk Bank assesses your child and sets the quantity you may request. '
                    'Contact the milk bank if you think this is a mistake. Walk-in requests are not accepted.',
              ].join('\n'),
              actions: [
                OutlinedButton(onPressed: () => milkLinkGo(context, Modules.assessment.path), child: const Text('View my assessment')),
                OutlinedButton(onPressed: () => milkLinkGo(context, Modules.myApplication.path), child: const Text('View my application')),
              ],
            ),
          ]);
        }
        _applyPrefill(mapOf(el['prefill']));
        final total = requestTotalMl(_qty.text.trim(), _daysCtl.text.trim());
        final locked = _createdId != null; // fields are fixed once the request exists
        return Form(
          key: _form,
          child: PortalPage(
            title: 'Request Donor Milk',
            subtitle: 'For ${child['name'] ?? 'your child'} · ${rec['recipientCode']}',
            children: [
              if (_error != null) ...[ErrorBanner(_error!), const SizedBox(height: 12)],
              // At-a-glance band: what was assessed and what the milk bank holds now.
              MemberGrid(minWidth: 220, maxColumns: 3, gap: 16, children: [
                _GlanceTile(icon: Icons.child_care_outlined, label: 'Child', value: '${child['name'] ?? '—'}',
                    note: child['dateOfBirth'] == null ? null : 'Born ${day(child['dateOfBirth'])}'),
                _GlanceTile(icon: Icons.assignment_turned_in_outlined, label: 'Assessed quantity', value: ml(a['assessedQuantityMl']),
                    note: '${day(a['periodStart'])} to ${day(a['periodEnd'])}'),
                _GlanceTile(
                  icon: sufficient ? Icons.check_circle_outline : Icons.hourglass_bottom,
                  label: 'Released milk available now',
                  value: formatMl(available),
                  note: sufficient ? 'Enough for your assessed quantity' : 'Below your assessed quantity',
                  color: sufficient ? MilkLinkColors.success : MilkLinkColors.warning,
                ),
              ]),
              const SizedBox(height: MilkLinkSpacing.xl),
              PanelRow(flex: const [2, 1], minWidth: 360, children: [
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _StepCard(
                    number: 1,
                    title: 'Where will your baby receive the milk?',
                    child: MemberGrid(minWidth: 220, maxColumns: 2, gap: 12, children: [
                      for (final t in const [
                        ('Outpatient', 'At home', 'You collect the milk from the milk bank for your baby at home.', Icons.home_outlined),
                        ('Inpatient', 'In hospital', 'Your baby is admitted; the milk goes to the hospital ward.', Icons.local_hospital_outlined),
                      ])
                        _ChoiceTile(
                          icon: t.$4,
                          title: '${t.$1} (${t.$2.toLowerCase()})',
                          body: t.$3,
                          selected: _type == t.$1,
                          onTap: locked ? null : () => setState(() => _type = t.$1),
                        ),
                    ]),
                  ),
                  gap,
                  _StepCard(
                    number: 2,
                    title: 'Request details',
                    child: FormGrid(maxColumns: 2, children: [
                      FormSpan(TextFormField(
                        controller: _qty,
                        enabled: !locked,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Requested volume per day (mL) *'),
                        validator: (v) => (num.tryParse((v ?? '').trim()) ?? 0) > 0 ? null : 'Enter the daily volume in mL',
                      )),
                      FormSpan(TextFormField(
                        controller: _daysCtl,
                        enabled: !locked,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => setState(() {}),
                        decoration: const InputDecoration(labelText: 'Number of days *'),
                        validator: (v) {
                          final n = int.tryParse((v ?? '').trim());
                          return n == null || n < 1 || n > 90 ? 'Enter 1 to 90 days' : null;
                        },
                      )),
                      FormSpan(
                        InfoBanner('Total requested volume: ${total > 0 ? formatMl(total) : '—'} (daily volume × number of days)',
                            icon: Icons.calculate_outlined),
                        span: 2,
                      ),
                      FormSpan(TextFormField(
                        controller: _weight,
                        enabled: !locked,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(labelText: "Baby's current weight in kg (optional)"),
                        validator: (v) {
                          final t = (v ?? '').trim();
                          if (t.isEmpty) return null;
                          final n = num.tryParse(t);
                          return n == null || n < 0.2 || n > 30 ? 'Enter a weight between 0.2 and 30 kg' : null;
                        },
                      )),
                      if (_type == 'Inpatient') ...[
                        FormSpan(TextFormField(
                          controller: _facility,
                          enabled: !locked,
                          maxLength: 150,
                          decoration: const InputDecoration(labelText: 'Hospital / facility *'),
                          validator: (v) => _type == 'Inpatient' && (v ?? '').trim().isEmpty ? 'Enter the facility' : null,
                        )),
                        FormSpan(TextFormField(
                          controller: _ward,
                          enabled: !locked,
                          maxLength: 100,
                          decoration: const InputDecoration(labelText: 'Ward *'),
                          validator: (v) => _type == 'Inpatient' && (v ?? '').trim().isEmpty ? 'Enter the ward' : null,
                        )),
                      ],
                      FormSpan(
                        TextFormField(
                          controller: _diagnosis,
                          enabled: !locked,
                          maxLength: 1000,
                          minLines: 2,
                          maxLines: 4,
                          decoration: const InputDecoration(labelText: 'Diagnosis or reason, as written by the doctor (optional)', alignLabelWithHint: true),
                        ),
                        span: 2,
                      ),
                      FormSpan(
                        TextFormField(
                          controller: _notes,
                          enabled: !locked,
                          maxLength: 1000,
                          decoration: const InputDecoration(labelText: 'Notes for the Human Milk Bank (optional)'),
                        ),
                        span: 2,
                      ),
                    ]),
                  ),
                  gap,
                  _StepCard(
                    number: 3,
                    title: 'Supporting documents',
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      const Text('Attach the doctor\'s prescription and clinical abstract. The milk bank reviews them before reserving milk. '
                          'PDF, JPG, PNG or WEBP, up to 10 MB each.'),
                      const SizedBox(height: 8),
                      Wrap(spacing: 8, runSpacing: 8, children: [
                        for (final e in documentKinds.entries)
                          OutlinedButton.icon(
                            onPressed: _submitting ? null : () => _addDoc(e.key),
                            icon: const Icon(Icons.attach_file),
                            label: Text('Add ${e.value.toLowerCase()}'),
                          ),
                      ]),
                      const SizedBox(height: 8),
                      const SizedBox(height: 4),
                      MemberGrid(minWidth: 260, maxColumns: 2, gap: 12, children: [
                        for (final d in _docs)
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: MilkLinkColors.paleBlue.withValues(alpha: 0.5),
                              borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
                            ),
                            child: Row(children: [
                              Icon(d.file.mimeType == 'application/pdf' ? Icons.picture_as_pdf_outlined : Icons.image_outlined, color: MilkLinkColors.primary),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                  Text(d.file.filename, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w600)),
                                  Text('${documentKinds[d.kind]} · ${(d.file.bytes.length / 1024).ceil()} KB${d.error != null ? ' · ${d.error}' : ''}',
                                      style: Theme.of(context).textTheme.bodySmall),
                                ]),
                              ),
                              if (d.state == 'Uploading')
                                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                              else if (d.state == 'Waiting' && !locked)
                                IconButton(tooltip: 'Remove', icon: const Icon(Icons.close), onPressed: () => setState(() => _docs.remove(d)))
                              else
                                StatusBadge(d.state),
                            ]),
                          ),
                      ]),
                    ]),
                  ),
                ]),
                Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  MemberCard(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('From your record', style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      FieldList([
                        ('Parent / guardian', [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ')),
                        ('Contact number', g['contactNumber']?.toString()),
                        ('Child', child['name']?.toString()),
                        ('Date of birth', day(child['dateOfBirth'])),
                        ('Gestation at birth', child['gestationWeeks'] == null ? null : '${child['gestationWeeks']} weeks'),
                      ], minColumnWidth: 160),
                    ]),
                  ),
                  gap,
                  if (!sufficient) ...[
                    const InfoBanner('Available milk is below your assessed quantity. You may still submit; your request stays Pending until milk is reserved.',
                        icon: Icons.hourglass_bottom),
                    gap,
                  ],
                  MemberCard(
                    color: MilkLinkColors.paleBlue.withValues(alpha: 0.45),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('4. Review and submit',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      const Text('The milk bank reviews your request with your child\'s assessment and documents, then reserves milk.'),
                      const SizedBox(height: 12),
                      for (final s in const ['Pending: under review', 'Reserved: milk set aside', 'Dispensed', 'Done: you sign on receipt'])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(children: [
                            const Icon(Icons.radio_button_unchecked, size: 16, color: MilkLinkColors.primary),
                            const SizedBox(width: 8),
                            Flexible(child: Text(s, style: Theme.of(context).textTheme.bodySmall)),
                          ]),
                        ),
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _submitting ? null : _submit,
                        icon: const Icon(Icons.send),
                        label: Text(_submitting ? 'Submitting…' : (locked ? 'Retry failed uploads' : 'Submit request')),
                      ),
                      if (locked) ...[
                        const SizedBox(height: 8),
                        OutlinedButton(onPressed: () => milkLinkGo(context, '/app/requests/$_createdId'), child: const Text('Go to my request')),
                      ],
                    ]),
                  ),
                ]),
              ]),
            ],
          ),
        );
      },
    );
  }
}

/// Numbered section of the guided request form.
class _StepCard extends StatelessWidget {
  const _StepCard({required this.number, required this.title, required this.child});
  final int number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MemberCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          CircleAvatar(radius: 16, backgroundColor: MilkLinkColors.primary,
              child: Text('$number', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
          const SizedBox(width: 12),
          Expanded(
            child: Text(title,
                style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 16),
        child,
      ]),
    );
  }
}

/// Selectable card for the request type. Null [onTap] once the request exists.
class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.icon, required this.title, required this.body, required this.selected, required this.onTap});
  final IconData icon;
  final String title;
  final String body;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: selected ? MilkLinkColors.paleBlue : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        side: BorderSide(color: selected ? MilkLinkColors.primary : MilkLinkColors.paleBlue, width: selected ? 2 : 1),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: MilkLinkColors.primary, size: 28),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(body, style: theme.textTheme.bodySmall),
              ]),
            ),
            Icon(selected ? Icons.check_circle : Icons.radio_button_unchecked, color: MilkLinkColors.primary),
          ]),
        ),
      ),
    );
  }
}

/// One figure in the at-a-glance band above the request form.
class _GlanceTile extends StatelessWidget {
  const _GlanceTile({required this.icon, required this.label, required this.value, this.note, this.color = MilkLinkColors.primary});
  final IconData icon;
  final String label;
  final String value;
  final String? note;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      padding: const EdgeInsets.all(MilkLinkSpacing.md),
      child: Row(children: [
        CircleAvatar(radius: 22, backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: theme.textTheme.bodySmall),
            Text(value, style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700),
                overflow: TextOverflow.ellipsis),
            if (note != null) Text(note!, style: theme.textTheme.bodySmall?.copyWith(color: color)),
          ]),
        ),
      ]),
    );
  }
}

/// Full-width notice with an icon, text and actions (open request, not eligible).
class _NoticeCard extends StatelessWidget {
  const _NoticeCard({required this.icon, required this.color, required this.title, required this.body, required this.actions});
  final IconData icon;
  final Color color;
  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      color: color.withValues(alpha: 0.08),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(icon, color: color, size: 36),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            Text(body),
            const SizedBox(height: 16),
            Wrap(spacing: 8, runSpacing: 8, children: actions),
          ]),
        ),
      ]),
    );
  }
}

// ============================================================ request workspace

/// One request: summary, timeline, documents and history, with the actions the
/// user's role allows at the current status. Recipients see their own request.
class RequestWorkspace extends StatefulWidget {
  const RequestWorkspace({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<RequestWorkspace> createState() => _RequestWorkspaceState();
}

class _RequestWorkspaceState extends State<RequestWorkspace> {
  bool _busy = false;

  ApiClient get _api => widget.auth.api;
  AppUser get _u => widget.auth.user!;
  String get _base => '/requests/${widget.id}';

  Future<void> _run(Future<void> Function() call, Future<void> Function() reload, [String done = 'Saved.']) async {
    setState(() => _busy = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      await call();
      await reload();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel(Future<void> Function() reload) async {
    final reason = await showDecisionDialog(context,
        title: 'Cancel request',
        message: 'Reserved volume that was not dispensed returns to its batches. Dispensed milk is never restored. '
            'The reason is recorded and the family is notified.',
        confirm: 'Cancel request',
        requireReason: true,
        destructive: true);
    if (reason == null) return;
    await _run(() => _api.post('$_base/cancel', body: {'reason': reason}), reload, 'Request canceled.');
  }

  Future<void> _reserve(Map<String, dynamic> r, Future<void> Function() reload) async {
    try {
      final a = mapOf((await _api.get('$_base/availability')).data);
      if (!mounted) return;
      final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ReserveDialog(request: r, availability: a));
      if (body != null) await _run(() => _api.post('$_base/reserve', body: body), reload, 'Milk reserved.');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _dispense(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _DispenseDialog(request: r));
    if (body != null) await _run(() => _api.post('$_base/dispense', body: body), reload, 'Dispensing recorded.');
  }

  Future<void> _handover(Map<String, dynamic> r, Future<void> Function() reload) async {
    final out = await showDialog<_HandoverResult>(context: context, builder: (_) => _HandoverDialog(request: r));
    if (out == null) return;
    await _run(
      () => _api.multipart('$_base/handover',
          fields: out.fields, files: [UploadFile(field: 'signature', filename: 'signature.png', bytes: out.signature, mimeType: 'image/png')]),
      reload,
      'Hand-over signed. The request is Done.',
    );
  }

  Future<void> _attach(String kind, Future<void> Function() reload) async {
    final f = await pickDocument(context);
    if (f == null) return;
    await _run(() => _api.multipart('$_base/documents', fields: {'kind': kind}, files: [f]), reload, 'Document attached.');
  }

  /// Only accounts with dispensing or cancel permissions process requests; the backend checks again.
  List<Widget> _actions(Map<String, dynamic> r, Future<void> Function() reload) {
    if (!_u.canDo('dispensing', 'assign') && !_u.canDo('dispensing', 'edit') && !_u.canDo('requests', 'reject')) return const [];
    final st = '${r['status']}';
    final dispensed = mapOf(r['dispensing'])['releaseDate'] != null;
    Widget primary(String label, IconData icon, VoidCallback onTap) =>
        FilledButton.icon(onPressed: _busy ? null : onTap, icon: Icon(icon, size: 18), label: Text(label));
    Widget secondary(String label, IconData icon, VoidCallback onTap, {bool danger = false}) => OutlinedButton.icon(
          onPressed: _busy ? null : onTap,
          icon: Icon(icon, size: 18, color: danger ? MilkLinkColors.error : null),
          label: Text(label, style: danger ? const TextStyle(color: MilkLinkColors.error) : null),
        );
    return [
      if (st == 'Pending') primary('Reserve milk', Icons.playlist_add_check, () => _reserve(r, reload)),
      if (st == 'Reserved' && !dispensed) primary('Record dispensing', Icons.outbox_outlined, () => _dispense(r, reload)),
      if (st == 'Reserved' && dispensed) primary('Hand-over and signature', Icons.draw_outlined, () => _handover(r, reload)),
      if (st == 'Pending' || st == 'Reserved')
        secondary('Cancel request', Icons.cancel_outlined, () => _cancel(reload), danger: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final staff = _u.can(['requests.manage', 'inventory.manage', 'delivery.manage']);
    return AsyncBody<(Map<String, dynamic>, Map<String, dynamic>?)>(
      load: () async {
        final r = mapOf((await _api.get(_base)).data);
        Map<String, dynamic>? rev;
        if (staff) {
          try {
            rev = mapOf((await _api.get('$_base/review')).data);
          } catch (_) {
            // The request still opens; review data is supplementary.
          }
        }
        return (r, rev);
      },
      builder: (context, data, reload) {
        final (r, rev) = data;
        final owner = _u.isRecipient;
        final patient = mapOf(r['patientSnapshot']);
        final assess = rev != null && rev['assessment'] is Map ? mapOf(rev['assessment']) : mapOf(r['assessmentSnapshot']);
        final rec = mapOf(rev?['recipient']);
        final child = mapOf(rec['child']);
        final g = mapOf(rec['guardian']);
        final disp = mapOf(r['dispensing']);
        final hand = mapOf(r['handover']);
        final cancel = mapOf(r['cancellation']);
        final reservation = mapOf(r['reservation']);
        final docs = mapOf(r['documents']);
        final canAttach = r['status'] == 'Pending' && (owner || _u.can(['requests.manage']));
        final actions = _actions(r, reload);
        String? who(dynamic u) => u is Map ? '${u['fullName']}' : null;
        final pdf = hand['confirmationPdf'] is Map ? [mapOf(hand['confirmationPdf'])] : const <Map<String, dynamic>>[];
        return DetailWorkspace(
          title: '${r['requestNumber']}',
          subtitle: '${r['requestType']} request · ${day(r['requestDate'])} · ${r['childName']}',
          status: '${r['status']}',
          onBack: () => milkLinkGo(context, owner ? Modules.myRequests.path : Modules.requests.path),
          actions: [OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh'))],
          main: [
            if (_busy) const LinearProgressIndicator(),
            if (rev != null && r['status'] == 'Pending')
              for (final m in (rev['notes'] as List?) ?? const []) InfoBanner('$m', icon: Icons.warning_amber, color: MilkLinkColors.warning),
            if (r['status'] == 'Canceled')
              InfoBanner('Canceled${who(cancel['canceledBy']) == null ? '' : ' by ${who(cancel['canceledBy'])}'} on ${when(cancel['canceledAt'])}: '
                  '${cancel['reason'] ?? '—'}', icon: Icons.cancel_outlined, color: MilkLinkColors.error),
            Panel(
              title: 'Request and medical information',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                StatLine([
                  ('Per day', ml(r['dailyVolumeMl'])),
                  ('Duration', _days(r['durationDays'])),
                  ('Total requested', ml(r['requestedQuantityMl'])),
                  ('Reserved', ml(reservation['reservedQuantityMl'])),
                  ('Dispensed', ml(disp['dispensedQuantityMl'])),
                  ('Received', ml(hand['quantityReceivedMl'])),
                ]),
                gap,
                FieldList([
                  ('Type', '${r['requestType']}'),
                  ('Facility and ward', r['facility'] == null ? null : '${r['facility']} · ${r['ward'] ?? ''}'),
                  ('Age at request', patient['ageDays'] == null ? null : '${patient['ageDays']} days'),
                  ('Weight', patient['weightKg'] == null ? null : '${patient['weightKg']} kg'),
                  if (!owner) ('Diagnosis', patient['diagnosis']?.toString()),
                  ('Notes', r['notes']?.toString()),
                  ('Requested by', who(r['requestedBy'])),
                  ('Submitted', when(r['requestDate'])),
                ]),
              ]),
            ),
            if (!owner)
              Panel(
                title: 'Recipient and child',
                child: FieldList([
                  ('Recipient code', rec['recipientCode']?.toString()),
                  ('Parent / guardian', g.isEmpty
                      ? '${r['recipientName']}'
                      : [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ')),
                  ('Contact number', g['contactNumber']?.toString()),
                  ('Child', child['name']?.toString() ?? '${r['childName']}'),
                  ('Date of birth', child['dateOfBirth'] == null ? null : day(child['dateOfBirth'])),
                  ('Gestation at birth', child['gestationWeeks'] == null ? null : '${child['gestationWeeks']} weeks'),
                  ('Application', rev?['applicationReference']?.toString()),
                  if (r['application'] != null) ('Source', 'Created from the approved application'),
                ]),
              ),
            if (reservation['reservedAt'] != null)
              Panel(
                title: 'Dispensing history',
                child: FieldList([
                  ('Reserved', '${when(reservation['reservedAt'])}${who(reservation['reservedBy']) == null ? '' : ' · ${who(reservation['reservedBy'])}'}'),
                  ('Released', disp['releaseDate'] == null ? null : '${when(disp['releaseDate'])} · ${disp['method'] ?? ''}'),
                  ('Released by', who(disp['dispensedBy'])),
                  ('Quantity released', disp['dispensedQuantityMl'] == null ? null : ml(disp['dispensedQuantityMl'])),
                  ('Dispensing remarks', disp['remarks']?.toString()),
                  ('Received by', hand['receivedByName'] == null ? null : '${hand['receivedByName']} (${hand['relationship'] ?? '—'})'),
                  ('Quantity received', hand['quantityReceivedMl'] == null ? null : ml(hand['quantityReceivedMl'])),
                  ('Handed over', hand['handedOverAt'] == null ? null : when(hand['handedOverAt'])),
                  ('Signature', hand['signature'] == null ? null : 'Saved with the confirmation'),
                ]),
              ),
            if (pdf.isNotEmpty)
              Panel(title: 'Dispensing confirmation', child: DocumentList(api: _api, files: pdf, emptyText: 'Not generated yet.')),
            Panel(
              title: 'Supporting documents',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final e in documentKinds.entries) ...[
                  Row(children: [
                    Expanded(child: Text(e.value, style: Theme.of(context).textTheme.titleSmall)),
                    if (canAttach)
                      TextButton.icon(
                        onPressed: _busy ? null : () => _attach(e.key, reload),
                        icon: const Icon(Icons.upload_file, size: 18),
                        label: const Text('Attach'),
                      ),
                  ]),
                  DocumentList(api: _api, files: asMaps(docs[e.key]), emptyText: 'None attached.'),
                  const SizedBox(height: 8),
                ],
              ]),
            ),
            if (!owner && asMaps(r['allocations']).isNotEmpty)
              Panel(
                title: 'Reserved batches',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  // One label per reserved batch (same label as the batch details page).
                  if (canPrintBatchLabel(_u))
                    Wrap(spacing: 8, runSpacing: 8, children: [
                      for (final e in {
                        for (final a in asMaps(r['allocations']))
                          if (a['batch'] != null) '${a['batch'] is Map ? (a['batch']['_id'] ?? a['batch']['id']) : a['batch']}': a['batchNumber'],
                      }.entries)
                        OutlinedButton.icon(
                          onPressed: () => printBatchLabel(context, _api, e.key),
                          icon: const Icon(Icons.print_outlined),
                          label: Text('Print label · ${e.value ?? 'batch'}'),
                        ),
                    ]),
                  for (final a in asMaps(r['allocations']))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.science_outlined),
                      title: Text('Batch ${a['batchNumber'] ?? '—'}'),
                      subtitle: Text([
                        if (a['storageUnit'] != null) '${a['storageUnit']}',
                        'expires ${day(a['expirationDate'])}',
                        if (a['dispensedMl'] != null) 'dispensed ${ml(a['dispensedMl'])}',
                      ].join(' · ')),
                      trailing: Text(ml(a['quantityMl'])),
                    ),
                ]),
              ),
          ],
          side: [
            if (actions.isNotEmpty)
              Panel(
                title: 'Actions',
                child: Wrap(spacing: 8, runSpacing: 8, children: actions),
              ),
            Panel(title: 'Progress', child: StatusTimeline(requestTimeline(r))),
            Panel(
              title: 'Milk assessment',
              child: assess.isEmpty
                  ? const Text('No assessment is on record.')
                  : FieldList([
                      if (assess['volume'] != null) ('Requirement', milkRequirementText(assess)),
                      if (assess['frequency'] != null) ('Frequency', milkFrequencyLabels['${assess['frequency']}'] ?? '${assess['frequency']}'),
                      if (assess['dailyVolumeMl'] != null) ('Per day', ml(assess['dailyVolumeMl'])),
                      ('Total assessed', ml(assess['assessedQuantityMl'])),
                      ('Period', '${day(assess['periodStart'])} to ${day(assess['periodEnd'])}'),
                      if (rev != null) ('Current', rev['assessmentCurrent'] == true ? 'Yes' : 'No'),
                      if (!owner) ('Assessed by', who(assess['assessedBy'])),
                      if (!owner) ('Notes', assess['notes']?.toString()),
                    ], minColumnWidth: 160),
            ),
            if (rev != null && r['status'] == 'Pending')
              Panel(
                title: 'Inventory availability',
                child: Text('Released milk available now: ${formatMl(rev['availableMl'])}'
                    '${(rev['shortMl'] as num? ?? 0) > 0 ? '\nShort by ${formatMl(rev['shortMl'])}' : ''}'),
              ),
            if (!owner)
              Panel(
                title: 'Status history',
                child: Column(children: [
                  for (final h in asMaps(r['statusHistory']).reversed)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${h['from'] == null ? '' : '${requestLabel(h['from'])} to '}${requestLabel(h['to'])}'),
                      subtitle: Text([when(h['at']), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · ')),
                    ),
                ]),
              ),
          ],
        );
      },
    );
  }
}

/// Picks a date, then a time. Null if either picker is dismissed.
Future<DateTime?> _pickDateTime(BuildContext context, DateTime initial) async {
  final d = await showDatePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDate: initial);
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(initial));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

/// Approved, unexpired Stage D batches with volume left. Staff enter how many
/// mL to take from each batch; the total must equal the requested volume. The
/// server repeats every check and reserves atomically.
class _ReserveDialog extends StatefulWidget {
  const _ReserveDialog({required this.request, required this.availability});
  final Map<String, dynamic> request;
  final Map<String, dynamic> availability;

  @override
  State<_ReserveDialog> createState() => _ReserveDialogState();
}

class _ReserveDialogState extends State<_ReserveDialog> {
  final Map<String, TextEditingController> _qty = {};
  final _remarks = TextEditingController();

  late final List<Map<String, dynamic>> _batches = asMaps(widget.availability['batches']);

  num get _requested => (widget.availability['requestedQuantityMl'] as num?) ?? (widget.request['requestedQuantityMl'] as num? ?? 0);

  TextEditingController _ctl(String id) => _qty.putIfAbsent(id, TextEditingController.new);

  Map<String, num> get _picks => {
        for (final b in _batches)
          if ((num.tryParse(_ctl('${b['batchId']}').text.trim()) ?? 0) > 0) '${b['batchId']}': num.parse(_ctl('${b['batchId']}').text.trim()),
      };

  Map<String, num> get _available => {for (final b in _batches) '${b['batchId']}': (b['availableMl'] as num?) ?? 0};

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    _remarks.dispose();
    super.dispose();
  }

  /// Fills batches in list order (soonest expiry first) up to the requested volume.
  void _autofill() {
    var left = _requested;
    setState(() {
      for (final b in _batches) {
        final take = left <= 0 ? 0 : (left < ((b['availableMl'] as num?) ?? 0) ? left : (b['availableMl'] as num? ?? 0));
        _ctl('${b['batchId']}').text = take > 0 ? '$take' : '';
        left -= take;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final stockShort = (widget.availability['shortMl'] as num?) ?? 0;
    final picks = _picks;
    final errors = reservationErrors(picks, _available, _requested);
    final selected = picks.values.fold<num>(0, (s, v) => s + v);
    return AlertDialog(
      title: Text('Reserve milk for ${widget.request['requestNumber']}'),
      content: SizedBox(
        width: 860,
        height: 560,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Total requested: ${formatMl(_requested)} '
              '(${ml(widget.availability['dailyVolumeMl'])} × ${_days(widget.availability['durationDays'])}) · '
              'Available in Stage D: ${formatMl(widget.availability['availableMl'])}'),
          if (stockShort > 0)
            ErrorBanner('Stage D milk is short by ${formatMl(stockShort)}. The request stays Pending until enough milk is available.'),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(
              onPressed: _batches.isEmpty ? null : _autofill,
              icon: const Icon(Icons.auto_fix_high, size: 18),
              label: const Text('Fill from soonest-expiring batches'),
            ),
          ),
          Expanded(
            child: _batches.isEmpty
                ? const EmptyState('No approved, unexpired Stage D batch has volume left.', icon: Icons.inventory_2_outlined)
                : SingleChildScrollView(
                    child: DataTable(
                      columns: const [
                        DataColumn(label: Text('Batch')),
                        DataColumn(label: Text('Fridge')),
                        DataColumn(label: Text('Donations'), numeric: true),
                        DataColumn(label: Text('Available'), numeric: true),
                        DataColumn(label: Text('Expires')),
                        DataColumn(label: Text('Reserve (mL)')),
                      ],
                      rows: [
                        for (final b in _batches)
                          DataRow(cells: [
                            DataCell(Text('${b['batchNumber']}')),
                            DataCell(Text([b['facility'], b['storageUnit']].where((x) => x != null).join(' / '))),
                            DataCell(Text('${b['donationCount'] ?? '—'}')),
                            DataCell(Text(ml(b['availableMl']))),
                            DataCell(Text(day(b['expirationDate']))),
                            DataCell(SizedBox(
                              width: 120,
                              child: TextField(
                                controller: _ctl('${b['batchId']}'),
                                keyboardType: TextInputType.number,
                                inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                                decoration: const InputDecoration(isDense: true, hintText: '0'),
                                onChanged: (_) => setState(() {}),
                              ),
                            )),
                          ]),
                      ],
                    ),
                  ),
          ),
          const SizedBox(height: 8),
          Text('Selected: ${formatMl(selected)} of ${formatMl(_requested)} requested from ${picks.length} batch(es)', style: theme.textTheme.titleSmall),
          if (picks.isNotEmpty)
            for (final e in errors) Text(e, style: const TextStyle(color: MilkLinkColors.error)),
          TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton(
          onPressed: errors.isNotEmpty
              ? null
              : () => Navigator.pop(context, {
                    'allocations': [for (final e in picks.entries) {'batchId': e.key, 'quantityMl': e.value}],
                    if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
                  }),
          child: const Text('Confirm reservation'),
        ),
      ],
    );
  }
}

/// Records the actual release: quantity, method, date and time. The backend
/// takes the released volume from the reserved batches and records the admin.
class _DispenseDialog extends StatefulWidget {
  const _DispenseDialog({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_DispenseDialog> createState() => _DispenseDialogState();
}

class _DispenseDialogState extends State<_DispenseDialog> {
  String _method = 'Pickup';
  late final num _reserved = (mapOf(widget.request['reservation'])['reservedQuantityMl'] as num?) ?? 0;
  late final _qty = TextEditingController(text: _reserved > 0 ? '$_reserved' : '');
  final _remarks = TextEditingController();
  DateTime _at = DateTime.now();
  String? _error;

  @override
  void dispose() {
    _qty.dispose();
    _remarks.dispose();
    super.dispose();
  }

  void _save() {
    final q = num.tryParse(_qty.text.trim());
    if (q == null || q <= 0) return setState(() => _error = 'Enter the quantity released in mL');
    if (_reserved > 0 && q > _reserved) return setState(() => _error = 'Cannot release more than the reserved ${formatMl(_reserved)}');
    Navigator.pop(context, {
      'dispensedQuantityMl': q,
      'method': _method,
      'releasedAt': _at.toUtc().toIso8601String(),
      if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    final allocations = asMaps(widget.request['allocations']);
    return AlertDialog(
      scrollable: true,
      title: Text('Record dispensing · ${widget.request['requestNumber']}'),
      content: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ErrorBanner(_error!),
          Text('Reserved: ${formatMl(_reserved)} from ${allocations.length} batch(es)'),
          for (final a in allocations)
            Text('• Batch ${a['batchNumber'] ?? '—'} · ${ml(a['quantityMl'])}', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 8),
          const InfoBanner('The released volume is taken from the reserved batches; any reserved volume not released returns to them. '
              'This cannot be undone.', color: MilkLinkColors.warning),
          const SizedBox(height: 12),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Pickup', label: Text('Pickup'), icon: Icon(Icons.storefront_outlined)),
              ButtonSegment(value: 'Delivery', label: Text('Delivery'), icon: Icon(Icons.local_shipping_outlined)),
            ],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          const SizedBox(height: 12),
          TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Quantity released (mL) *')),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: () async {
              final d = await _pickDateTime(context, _at);
              if (d != null) setState(() => _at = d);
            },
            icon: const Icon(Icons.schedule),
            label: Text('Released ${formatDateTime(_at)}'),
          ),
          const SizedBox(height: 12),
          TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
        FilledButton(onPressed: _save, child: const Text('Record dispensing')),
      ],
    );
  }
}

typedef _HandoverResult = ({Map<String, String> fields, Uint8List signature});

/// Physical hand-over: the receiver signs on the pad (touch, mouse or
/// trackpad). A new signature is captured every time; nothing is reused.
/// The request becomes Done only after the server saves the signature.
class _HandoverDialog extends StatefulWidget {
  const _HandoverDialog({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_HandoverDialog> createState() => _HandoverDialogState();
}

class _HandoverDialogState extends State<_HandoverDialog> {
  late final num _dispensed = (mapOf(widget.request['dispensing'])['dispensedQuantityMl'] as num?) ?? 0;
  final _name = TextEditingController();
  final _relationship = TextEditingController();
  late final _qty = TextEditingController(text: _dispensed > 0 ? '$_dispensed' : '');
  final _remarks = TextEditingController();
  final _pad = SignatureController();
  DateTime _at = DateTime.now();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    for (final c in [_name, _relationship, _qty, _remarks]) {
      c.dispose();
    }
    _pad.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final q = num.tryParse(_qty.text.trim());
    String? err;
    if (_name.text.trim().length < 2) {
      err = 'Enter the full name of the person receiving the milk';
    } else if (q == null || q <= 0) {
      err = 'Enter the quantity received in mL';
    } else if (_dispensed > 0 && q > _dispensed) {
      err = 'Cannot receive more than the dispensed ${formatMl(_dispensed)}';
    } else if (_pad.isEmpty) {
      err = 'The receiver must sign on the pad';
    }
    if (err != null) return setState(() => _error = err);
    setState(() => _saving = true);
    final png = await _pad.toPng();
    if (!mounted) return;
    if (png == null) {
      setState(() {
        _saving = false;
        _error = 'The signature could not be captured. Clear the pad and sign again.';
      });
      return;
    }
    Navigator.pop<_HandoverResult>(context, (
      fields: {
        'receivedByName': _name.text.trim(),
        if (_relationship.text.trim().isNotEmpty) 'relationship': _relationship.text.trim(),
        'quantityReceivedMl': '$q',
        'handedOverAt': _at.toUtc().toIso8601String(),
        if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
      },
      signature: png,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text('Hand-over and signature · ${widget.request['requestNumber']}'),
      content: SizedBox(
        width: 600,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ErrorBanner(_error!),
          Text('Dispensed: ${formatMl(_dispensed)} · ${widget.request['childName'] ?? ''}'),
          const SizedBox(height: 12),
          FormGrid(maxColumns: 2, minFieldWidth: 240, children: [
            FormSpan(TextField(controller: _name, maxLength: 150, decoration: const InputDecoration(labelText: 'Full name of receiver *'))),
            FormSpan(TextField(
                controller: _relationship, maxLength: 100, decoration: const InputDecoration(labelText: 'Relationship to the patient'))),
            FormSpan(TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Quantity received (mL) *'))),
            FormSpan(OutlinedButton.icon(
              onPressed: () async {
                final d = await _pickDateTime(context, _at);
                if (d != null) setState(() => _at = d);
              },
              icon: const Icon(Icons.schedule),
              label: Text('Handed over ${formatDateTime(_at)}'),
            )),
          ]),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: Text('Signature of receiver *', style: Theme.of(context).textTheme.titleSmall)),
            TextButton.icon(onPressed: _saving ? null : _pad.clear, icon: const Icon(Icons.clear), label: const Text('Clear')),
          ]),
          SignaturePad(controller: _pad),
          const SizedBox(height: 4),
          Text('Sign with a finger, stylus, mouse or trackpad.', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 12),
          TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Close')),
        FilledButton(onPressed: _saving ? null : _save, child: const Text('Save signature and complete')),
      ],
    );
  }
}

