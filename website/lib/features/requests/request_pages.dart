import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

const documentKinds = requestDocumentKinds;

TableCol _statusCol() => TableCol('Status', (r) => StatusBadge(requestLabel(r['status'])), sortKey: 'status', text: (r) => requestLabel(r['status']));

// ============================================================ staff tables

/// Which slice of requests a staff table shows.
enum RequestView { active, history, dispensing, deliveries }

const _viewStatuses = <RequestView, List<String>>{
  RequestView.active: [
    'Submitted', 'UnderReview', 'ForCorrection', 'Approved', 'WaitingForMilkAvailability', 'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery',
  ],
  RequestView.history: ['Completed', 'Rejected', 'Cancelled'],
  RequestView.dispensing: ['ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery', 'Completed'],
  RequestView.deliveries: ['ForPickupOrDelivery', 'Completed'],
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
      if (widget.status == null && widget.view == RequestView.history) 'status': 'Completed',
      if (widget.status == null && widget.view == RequestView.dispensing) 'status': 'ReadyForRelease',
    },
    fixed: {if (widget.view == RequestView.deliveries) 'courierMe': 'true'},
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
        RequestView.deliveries => 'My Deliveries',
      };

  String get _subtitle => switch (widget.view) {
        RequestView.active => 'Review, approve, allocate and follow every open request.',
        RequestView.history => 'Completed, rejected and cancelled requests.',
        RequestView.dispensing => 'Requests being prepared, released, picked up or delivered.',
        RequestView.deliveries => 'Requests assigned to you for delivery.',
      };

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: _title,
      subtitle: _subtitle,
      children: [
        if (_available != null && widget.view != RequestView.history)
          InfoBanner('Released milk available for allocation: ${formatMl(_available)}', icon: Icons.local_drink_outlined),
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
            TableCol.field('Request no.', 'requestNumber', sortKey: 'requestNumber'),
            TableCol.field('Recipient', 'recipientName', sortKey: 'recipientName', flex: 2),
            TableCol.field('Child', 'childName', sortKey: 'childName', flex: 2),
            TableCol('Type', (r) => Text('${r['requestType']}${r['facility'] != null ? '\n${r['facility']}' : ''}', maxLines: 2, overflow: TextOverflow.ellipsis),
                sortKey: 'requestType', text: (r) => '${r['requestType']}${r['facility'] != null ? ' Â· ${r['facility']}' : ''}'),
            TableCol('Request date', (r) => Text(day(r['requestDate'])), sortKey: 'requestDate', text: (r) => day(r['requestDate'])),
            TableCol('Requested', (r) => Text(ml(r['requestedQuantityMl'])), sortKey: 'requestedQuantityMl', numeric: true,
                text: (r) => ml(r['requestedQuantityMl'])),
            TableCol('Approved', (r) => Text(ml(r['approvedQuantityMl'])), sortKey: 'approvedQuantityMl', numeric: true,
                text: (r) => ml(r['approvedQuantityMl'])),
            _statusCol(),
          ],
          rowActions: [RowAction('Open', Icons.open_in_new, (r) => milkLinkGo(context, '/app/requests/${r['_id']}'))],
        ),
      ],
    );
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
          if (r['status'] == 'WaitingForMilkAvailability') ...[
            const SizedBox(height: 16),
            const InfoBanner('Your request is approved and waiting for milk to become available. You will be notified.', icon: Icons.hourglass_bottom),
          ],
          if (r['status'] == 'ForCorrection') ...[
            const SizedBox(height: 16),
            const InfoBanner('Staff asked for a correction. Open the full details to update and resubmit your request.', icon: Icons.edit_note),
          ],
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => milkLinkGo(context, '/app/requests/${r['_id']}'),
            icon: const Icon(Icons.open_in_new),
            label: Text(r['status'] == 'ForCorrection' ? 'Open and correct' : 'View full details'),
          ),
        ]),
      ),
      gap,
      // Key figures.
      MemberGrid(minWidth: 220, maxColumns: 4, gap: 16, children: [
        figure(Icons.event_note_outlined, 'Submitted', day(r['requestDate'])),
        figure(r['requestType'] == 'Inpatient' ? Icons.local_hospital_outlined : Icons.home_outlined, 'Request type', '${r['requestType'] ?? '—'}'),
        figure(Icons.local_drink_outlined, 'Requested', ml(r['requestedQuantityMl'])),
        figure(fulfilled != null ? Icons.task_alt : Icons.verified_outlined, fulfilled != null ? 'Fulfilled' : 'Approved',
            fulfilled != null ? formatDate(fulfilled) : ml(r['approvedQuantityMl'])),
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
          _figure(context, 'Requested', ml(r['requestedQuantityMl'])),
          _figure(context, 'Approved', ml(r['approvedQuantityMl'])),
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
  final _qty = TextEditingController();
  final _facility = TextEditingController();
  final _ward = TextEditingController();
  final _weight = TextEditingController();
  final _diagnosis = TextEditingController();
  final _notes = TextEditingController();
  bool _wait = false;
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
    if (_qty.text.isEmpty && p['requestedQuantityMl'] != null) _qty.text = '${p['requestedQuantityMl']}';
  }

  @override
  void dispose() {
    for (final c in [_qty, _facility, _ward, _weight, _diagnosis, _notes]) {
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
    final err = requestFormError(type: _type, quantity: _qty.text, facility: _facility.text, ward: _ward.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    setState(() => _submitting = true);
    try {
      if (_createdId == null) {
        final r = await _api.post('/requests', headers: {'Idempotency-Key': _key}, body: {
          'requestType': _type,
          'requestedQuantityMl': num.parse(_qty.text.trim()),
          'willingToWait': _wait,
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
        if (_qty.text.isEmpty && a['assessedQuantityMl'] != null && _createdId == null) _qty.text = '${a['assessedQuantityMl']}';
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
                        decoration: const InputDecoration(labelText: 'Requested quantity (mL) *'),
                        validator: (v) => (num.tryParse((v ?? '').trim()) ?? 0) > 0 ? null : 'Enter the quantity in mL',
                      )),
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
                      FormSpan(
                        CheckboxListTile(
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: const Text('I am willing to wait'),
                          subtitle: Text(sufficient
                              ? 'If milk runs short before your request is approved, keep it waiting instead of refusing it.'
                              : 'Released milk is below your assessed quantity right now. Tick this to keep your request waiting until milk is available.'),
                          value: _wait,
                          onChanged: locked ? null : (v) => setState(() => _wait = v ?? false),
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
                      const Text('Attach the doctor\'s prescription. Staff need it to approve the request. PDF, JPG, PNG or WEBP, up to 10 MB each.'),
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
                    const InfoBanner('Available milk is below your assessed quantity. You may still submit and choose "I am willing to wait".',
                        icon: Icons.hourglass_bottom),
                    gap,
                  ],
                  MemberCard(
                    color: MilkLinkColors.paleBlue.withValues(alpha: 0.45),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Text('4. Review and submit',
                          style: Theme.of(context).textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 8),
                      const Text('Staff review the request against the current assessment. The approved quantity cannot be more than the assessed quantity.'),
                      const SizedBox(height: 12),
                      for (final s in const ['Submitted', 'Reviewed by staff', 'Prepared and released', 'Received by you'])
                        Padding(
                          padding: const EdgeInsets.only(bottom: 4),
                          child: Row(children: [
                            const Icon(Icons.radio_button_unchecked, size: 16, color: MilkLinkColors.primary),
                            const SizedBox(width: 8),
                            Text(s, style: Theme.of(context).textTheme.bodySmall),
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

  Future<void> _withReason(String path, String title, Future<void> Function() reload,
      {String? action, String message = 'This is recorded in the request history and the family is notified.', bool destructive = false}) async {
    final reason = await showDecisionDialog(context,
        title: title, message: message, confirm: title, requireReason: true, destructive: destructive);
    if (reason == null) return;
    await _run(() => _api.post('$_base/$path', body: {if (action != null) 'action': action, 'reason': reason}), reload);
  }

  Future<void> _approve(Map<String, dynamic> r, Map<String, dynamic>? val, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ApproveDialog(request: r, validation: val));
    if (body != null) await _run(() => _api.post('$_base/review', body: body), reload, 'Request approved.');
  }

  Future<void> _allocate(Future<void> Function() reload) async {
    try {
      final s = mapOf((await _api.get('$_base/allocation-suggestion')).data);
      if (!mounted) return;
      final items = await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => _AllocateDialog(suggestion: s));
      if (items != null) await _run(() => _api.post('$_base/allocate', body: {'items': items}), reload, 'Bottles allocated.');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _dispense(Future<void> Function() reload) async {
    var couriers = const <Map<String, dynamic>>[];
    try {
      couriers = asMaps((await _api.get('/requests/couriers')).data);
    } catch (_) {
      // Courier list is optional.
    }
    if (!mounted) return;
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _DispenseDialog(couriers: couriers));
    if (body != null) await _run(() => _api.post('$_base/dispense', body: body), reload, 'Milk dispensed.');
  }

  Future<void> _complete(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _CompleteDialog(request: r));
    if (body != null) await _run(() => _api.post('$_base/complete', body: body), reload, 'Hand-over completed.');
  }

  Future<void> _resubmit(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _CorrectionDialog(request: r));
    if (body != null) await _run(() => _api.patch(_base, body: body), reload, 'Request corrected and resubmitted.');
  }

  Future<void> _attach(String kind, Future<void> Function() reload) async {
    final f = await pickDocument(context);
    if (f == null) return;
    await _run(() => _api.multipart('$_base/documents', fields: {'kind': kind}, files: [f]), reload, 'Document attached.');
  }

  List<Widget> _actions(Map<String, dynamic> r, Map<String, dynamic>? val, Future<void> Function() reload) {
    final st = '${r['status']}';
    final owner = _u.isRecipient;
    final review = _u.can(['requests.manage']);
    final inv = _u.can(['inventory.manage']);
    final release = _u.can(['inventory.manage', 'delivery.manage']);
    Widget primary(String label, IconData icon, VoidCallback onTap) =>
        FilledButton.icon(onPressed: _busy ? null : onTap, icon: Icon(icon, size: 18), label: Text(label));
    Widget secondary(String label, IconData icon, VoidCallback onTap, {bool danger = false}) => OutlinedButton.icon(
          onPressed: _busy ? null : onTap,
          icon: Icon(icon, size: 18, color: danger ? MilkLinkColors.error : null),
          label: Text(label, style: danger ? const TextStyle(color: MilkLinkColors.error) : null),
        );
    return [
      if (owner && st == 'ForCorrection') primary('Correct and resubmit', Icons.edit_outlined, () => _resubmit(r, reload)),
      if (review && st == 'Submitted')
        secondary('Start review', Icons.rate_review_outlined, () => _run(() => _api.post('$_base/review', body: {'action': 'startReview'}), reload)),
      if (review && (st == 'Submitted' || st == 'UnderReview')) ...[
        primary('Approve', Icons.check, () => _approve(r, val, reload)),
        secondary('Return for correction', Icons.undo, () => _withReason('review', 'Return for correction', reload, action: 'correction')),
        secondary('Reject', Icons.block, () => _withReason('review', 'Reject request', reload, action: 'reject', destructive: true), danger: true),
      ],
      if (review && st == 'WaitingForMilkAvailability') ...[
        primary('Check availability', Icons.refresh, () => _run(() => _api.post('$_base/recheck'), reload)),
        secondary('Reject', Icons.block, () => _withReason('review', 'Reject request', reload, action: 'reject', destructive: true), danger: true),
      ],
      if (inv && st == 'Approved') primary('Allocate bottles', Icons.playlist_add_check, () => _allocate(reload)),
      if (inv && st == 'ForPreparation') primary('Mark prepared', Icons.inventory_outlined, () => _run(() => _api.post('$_base/prepare'), reload)),
      if (inv && (st == 'ForPreparation' || st == 'ReadyForRelease'))
        secondary('Release allocation', Icons.remove_circle_outline, () => _withReason('deallocate', 'Release allocation', reload,
            message: 'The bottles return to available stock.')),
      if (release && st == 'ReadyForRelease') primary('Dispense', Icons.outbox_outlined, () => _dispense(reload)),
      if (release && st == 'ForPickupOrDelivery') primary('Complete hand-over', Icons.task_alt, () => _complete(r, reload)),
      if ((owner && recipientCancellable.contains(st)) || (!owner && !closedRequestStatuses.contains(st) && st != 'ForPickupOrDelivery'))
        secondary('Cancel request', Icons.cancel_outlined, () => _withReason('cancel', 'Cancel request', reload, destructive: true), danger: true),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final staffReview = _u.can(['requests.manage']);
    final staffStock = _u.can(['requests.manage', 'inventory.manage', 'delivery.manage']);
    return AsyncBody<(Map<String, dynamic>, Map<String, dynamic>?, num?)>(
      load: () async {
        final r = mapOf((await _api.get(_base)).data);
        Map<String, dynamic>? val;
        num? stock;
        if (staffReview) val = mapOf((await _api.get('$_base/validation')).data);
        if (staffStock) {
          try {
            stock = mapOf((await _api.get('/requests/stock')).data)['availableMl'] as num?;
          } catch (_) {}
        }
        return (r, val, stock);
      },
      builder: (context, data, reload) {
        final (r, val, stock) = data;
        final owner = _u.isRecipient;
        final patient = mapOf(r['patientSnapshot']);
        final assess = mapOf(r['assessmentSnapshot']);
        final disp = mapOf(r['dispensing']);
        final delivery = mapOf(disp['deliveryDetails']);
        final docs = mapOf(r['documents']);
        final open = !closedRequestStatuses.contains(r['status']);
        final canAttach = open && (owner || staffReview);
        final actions = _actions(r, val, reload);
        return DetailWorkspace(
          title: '${r['requestNumber']}',
          subtitle: '${r['requestType']} request Â· ${day(r['requestDate'])} Â· ${r['childName']}',
          status: '${r['status']}',
          onBack: () => milkLinkGo(context, owner ? Modules.myRequests.path : Modules.requests.path),
          actions: [OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh'))],
          main: [
            if (_busy) const LinearProgressIndicator(),
            if (val != null) ...[
              for (final m in (val['blocking'] as List?) ?? const []) ErrorBanner('$m'),
              for (final m in (val['warnings'] as List?) ?? const []) InfoBanner('$m', icon: Icons.warning_amber, color: MilkLinkColors.warning),
            ],
            if (r['status'] == 'ForCorrection' && owner)
              InfoBanner('Staff asked for a correction: ${mapOf(r['approval'])['decisionReason'] ?? 'see the history below'}.',
                  icon: Icons.info_outline, color: MilkLinkColors.warning),
            if (r['status'] == 'WaitingForMilkAvailability')
              const InfoBanner('This request is waiting for milk to become available because the family chose to wait.', icon: Icons.hourglass_bottom),
            Panel(
              title: 'Request',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                StatLine([
                  ('Requested', ml(r['requestedQuantityMl'])),
                  ('Approved', ml(r['approvedQuantityMl'])),
                  ('Dispensed', ml(disp['dispensedQuantityMl'])),
                  ('Willing to wait', r['willingToWait'] == true ? 'Yes' : 'No'),
                ]),
                gap,
                FieldList([
                  ('Child', '${r['childName']}'),
                  ('Parent / guardian', '${r['recipientName']}'),
                  ('Type', '${r['requestType']}'),
                  ('Facility and ward', r['facility'] == null ? null : '${r['facility']} Â· ${r['ward'] ?? ''}'),
                  ('Age at request', patient['ageDays'] == null ? null : '${patient['ageDays']} days'),
                  ('Weight', patient['weightKg'] == null ? null : '${patient['weightKg']} kg'),
                  if (!owner) ('Diagnosis', patient['diagnosis']?.toString()),
                  ('Reviewer note', mapOf(r['approval'])['decisionReason']?.toString()),
                ]),
              ]),
            ),
            if (disp['method'] != null)
              Panel(
                title: 'Release and hand-over',
                child: FieldList([
                  ('Method', '${disp['method']}'),
                  ('Released', when(disp['releaseDate'])),
                  ('Received by', disp['receivingPerson']?.toString()),
                  if (!owner || disp['method'] == 'Delivery') ('Delivery address', delivery['address']?.toString()),
                  ('Courier', mapOf(delivery['courier'])['fullName']?.toString()),
                  ('Delivered', when(delivery['deliveredAt'])),
                  ('Acknowledged by', delivery['acknowledgedBy']?.toString()),
                  ('Completed', when(disp['completedAt'])),
                ]),
              ),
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
                title: 'Allocated bottles',
                child: Column(children: [
                  for (final a in asMaps(r['allocations']))
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.local_drink_outlined),
                      title: Text('${mapOf(a['inventory'])['inventoryCode'] ?? ''} Â· batch ${mapOf(a['batch'])['batchNumber'] ?? 'â€”'}'),
                      subtitle: Text('${mapOf(a['inventory'])['facility'] ?? ''} / ${mapOf(a['inventory'])['storageUnit'] ?? ''} Â· '
                          'expires ${day(mapOf(a['inventory'])['expirationDate'])}'),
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
              title: 'Assessment at request',
              child: assess.isEmpty
                  ? const Text('No assessment was on record when this request was made.')
                  : FieldList([
                      ('Assessed quantity', ml(assess['assessedQuantityMl'])),
                      ('Period', '${day(assess['periodStart'])} to ${day(assess['periodEnd'])}'),
                      if (!owner) ('Notes', assess['notes']?.toString()),
                    ], minColumnWidth: 160),
            ),
            if (stock != null)
              Panel(
                title: 'Inventory availability',
                child: Text('Released milk available for allocation: ${formatMl(stock)}'),
              ),
            if (!owner)
              Panel(
                title: 'Review history',
                child: Column(children: [
                  for (final h in asMaps(r['statusHistory']).reversed)
                    ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('${h['from'] == null ? '' : '${requestLabel(h['from'])} to '}${requestLabel(h['to'])}'),
                      subtitle: Text([when(h['at']), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' Â· ')),
                    ),
                ]),
              ),
          ],
        );
      },
    );
  }
}

class _ApproveDialog extends StatefulWidget {
  const _ApproveDialog({required this.request, this.validation});
  final Map<String, dynamic> request;
  final Map<String, dynamic>? validation;

  @override
  State<_ApproveDialog> createState() => _ApproveDialogState();
}

class _ApproveDialogState extends State<_ApproveDialog> {
  late final _qty = TextEditingController(text: '${widget.request['requestedQuantityMl']}');
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final assessed = mapOf(mapOf(widget.validation)['assessment'])['assessedQuantityMl'] as num?;
    return AlertDialog(
      scrollable: true,
      title: Text('Approve ${widget.request['requestNumber']}'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Requested: ${formatMl(widget.request['requestedQuantityMl'])}${assessed == null ? '' : ' Â· Assessed: ${formatMl(assessed)}'}'),
            const SizedBox(height: 12),
            TextFormField(
              controller: _qty,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Approved quantity (mL)'),
              validator: (v) {
                final n = num.tryParse((v ?? '').trim());
                if (n == null || n <= 0) return 'Enter the approved quantity';
                if (assessed != null && n > assessed) return 'Cannot be more than the assessed ${formatMl(assessed)}';
                return null;
              },
            ),
            TextFormField(controller: _note, maxLength: 2000, decoration: const InputDecoration(labelText: 'Note (optional)')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, {
              'action': 'approve',
              'approvedQuantityMl': num.parse(_qty.text.trim()),
              if (_note.text.trim().isNotEmpty) 'reason': _note.text.trim(),
            });
          },
          child: const Text('Approve'),
        ),
      ],
    );
  }
}

class _AllocateDialog extends StatefulWidget {
  const _AllocateDialog({required this.suggestion});
  final Map<String, dynamic> suggestion;

  @override
  State<_AllocateDialog> createState() => _AllocateDialogState();
}

class _AllocateDialogState extends State<_AllocateDialog> {
  final Map<String, TextEditingController> _qty = {};

  @override
  void initState() {
    super.initState();
    final plan = {for (final p in asMaps(widget.suggestion['plan'])) '${p['inventoryId']}': p['quantityMl']};
    for (final b in asMaps(widget.suggestion['bottles'])) {
      _qty['${b['_id']}'] = TextEditingController(text: plan['${b['_id']}']?.toString() ?? '')..addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  num get _total => _qty.values.fold<num>(0, (s, c) => s + (num.tryParse(c.text.trim()) ?? 0));

  @override
  Widget build(BuildContext context) {
    final bottles = asMaps(widget.suggestion['bottles']);
    final short = widget.suggestion['shortMl'] as num? ?? 0;
    final theme = Theme.of(context);
    return AlertDialog(
      title: const Text('Allocate bottles'),
      content: SizedBox(
        width: 760,
        height: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const InfoBanner('Suggested by earliest expiry first. Adjust the amounts if needed.'),
          if (short > 0) ErrorBanner('Available stock is short by ${formatMl(short)}.'),
          Container(
            color: MilkLinkColors.paleBlue.withValues(alpha: 0.6),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            child: Row(children: [
              Expanded(flex: 2, child: Text('Bottle', style: theme.textTheme.labelLarge)),
              Expanded(flex: 2, child: Text('Location', style: theme.textTheme.labelLarge)),
              Expanded(child: Text('Expires', style: theme.textTheme.labelLarge)),
              Expanded(child: Text('Available', style: theme.textTheme.labelLarge, textAlign: TextAlign.right)),
              SizedBox(width: 110, child: Text('Allocate (mL)', style: theme.textTheme.labelLarge, textAlign: TextAlign.right)),
            ]),
          ),
          Expanded(
            child: ListView(children: [
              for (final b in bottles)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: MilkLinkColors.paleBlue))),
                  child: Row(children: [
                    Expanded(flex: 2, child: Text('${b['inventoryCode']}')),
                    Expanded(flex: 2, child: Text('${b['facility'] ?? ''} / ${b['storageUnit'] ?? ''}')),
                    Expanded(child: Text(day(b['expirationDate']))),
                    Expanded(child: Text(ml(b['availableMl']), textAlign: TextAlign.right)),
                    const SizedBox(width: 10),
                    SizedBox(
                      width: 100,
                      child: TextField(controller: _qty['${b['_id']}'], textAlign: TextAlign.right, decoration: const InputDecoration(isDense: true)),
                    ),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          Text('Total to allocate: ${formatMl(_total)}', textAlign: TextAlign.right, style: theme.textTheme.titleSmall),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _total <= 0
              ? null
              : () {
                  final items = <Map<String, dynamic>>[];
                  _qty.forEach((id, c) {
                    final q = num.tryParse(c.text.trim());
                    if (q != null && q > 0) items.add({'inventoryId': id, 'quantityMl': q});
                  });
                  Navigator.pop(context, items);
                },
          child: const Text('Allocate'),
        ),
      ],
    );
  }
}

class _DispenseDialog extends StatefulWidget {
  const _DispenseDialog({required this.couriers});
  final List<Map<String, dynamic>> couriers;

  @override
  State<_DispenseDialog> createState() => _DispenseDialogState();
}

class _DispenseDialogState extends State<_DispenseDialog> {
  String _method = 'Pickup';
  final _person = TextEditingController();
  final _address = TextEditingController();
  String? _courier;

  @override
  void dispose() {
    _person.dispose();
    _address.dispose();
    super.dispose();
  }

  bool get _valid => _method == 'Pickup' || _address.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Dispense milk'),
      content: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const InfoBanner('Dispensing deducts the allocated milk from the bottles. This cannot be undone.', color: MilkLinkColors.warning),
          const SizedBox(height: 8),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'Pickup', label: Text('Pickup'), icon: Icon(Icons.storefront_outlined)),
              ButtonSegment(value: 'Delivery', label: Text('Delivery'), icon: Icon(Icons.local_shipping_outlined)),
            ],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          const SizedBox(height: 12),
          if (_method == 'Pickup')
            TextField(controller: _person, maxLength: 150, decoration: const InputDecoration(labelText: 'Person picking up (optional now)'))
          else ...[
            TextField(
              controller: _address,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(labelText: 'Delivery address or ward *'),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _courier,
              decoration: const InputDecoration(labelText: 'Courier (optional)'),
              items: [for (final c in widget.couriers) DropdownMenuItem(value: '${c['_id']}', child: Text('${c['fullName']}'))],
              onChanged: (v) => setState(() => _courier = v),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _valid
              ? () => Navigator.pop(context, {
                    'method': _method,
                    if (_person.text.trim().isNotEmpty) 'receivingPerson': _person.text.trim(),
                    if (_method == 'Delivery') 'address': _address.text.trim(),
                    if (_method == 'Delivery' && _courier != null) 'courierId': _courier,
                  })
              : null,
          child: const Text('Dispense'),
        ),
      ],
    );
  }
}

class _CompleteDialog extends StatefulWidget {
  const _CompleteDialog({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_CompleteDialog> createState() => _CompleteDialogState();
}

class _CompleteDialogState extends State<_CompleteDialog> {
  late final _recv = TextEditingController(text: '${mapOf(widget.request['dispensing'])['receivingPerson'] ?? ''}');
  final _ack = TextEditingController();
  final _form = GlobalKey<FormState>();

  bool get _inpatient => widget.request['requestType'] == 'Inpatient';

  @override
  void dispose() {
    _recv.dispose();
    _ack.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Complete hand-over'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _form,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextFormField(controller: _recv, maxLength: 150, decoration: const InputDecoration(labelText: 'Received by (name)')),
            TextFormField(
              controller: _ack,
              maxLength: 150,
              decoration: InputDecoration(labelText: _inpatient ? 'Acknowledged by ward staff *' : 'Acknowledged by (optional)'),
              validator: (v) => _inpatient && (v ?? '').trim().isEmpty ? 'Inpatient requests need the ward staff acknowledgment' : null,
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            Navigator.pop(context, {
              if (_recv.text.trim().isNotEmpty) 'receivingPerson': _recv.text.trim(),
              if (_ack.text.trim().isNotEmpty) 'acknowledgedBy': _ack.text.trim(),
            });
          },
          child: const Text('Complete'),
        ),
      ],
    );
  }
}

class _CorrectionDialog extends StatefulWidget {
  const _CorrectionDialog({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_CorrectionDialog> createState() => _CorrectionDialogState();
}

class _CorrectionDialogState extends State<_CorrectionDialog> {
  late String _type = '${widget.request['requestType']}';
  late final _qty = TextEditingController(text: '${widget.request['requestedQuantityMl'] ?? ''}');
  late final _facility = TextEditingController(text: '${widget.request['facility'] ?? ''}');
  late final _ward = TextEditingController(text: '${widget.request['ward'] ?? ''}');
  late final _weight = TextEditingController(text: '${mapOf(widget.request['patientSnapshot'])['weightKg'] ?? ''}');
  late bool _wait = widget.request['willingToWait'] == true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_qty, _facility, _ward, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Correct and resubmit'),
      content: SizedBox(
        width: 600,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_error != null) ErrorBanner(_error!),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'Outpatient', label: Text('Outpatient')), ButtonSegment(value: 'Inpatient', label: Text('Inpatient'))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            const SizedBox(height: 12),
            FormGrid(maxColumns: 2, minFieldWidth: 240, children: [
              FormSpan(TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Requested quantity (mL)'))),
              FormSpan(TextField(controller: _weight, decoration: const InputDecoration(labelText: "Baby's current weight in kg (optional)"))),
              if (_type == 'Inpatient') ...[
                FormSpan(TextField(controller: _facility, maxLength: 150, decoration: const InputDecoration(labelText: 'Hospital / facility'))),
                FormSpan(TextField(controller: _ward, maxLength: 100, decoration: const InputDecoration(labelText: 'Ward'))),
              ],
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Willing to wait if milk is not available right away'),
              value: _wait,
              onChanged: (v) => setState(() => _wait = v),
            ),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final err = requestFormError(type: _type, quantity: _qty.text, facility: _facility.text, ward: _ward.text);
            if (err != null) {
              setState(() => _error = err);
              return;
            }
            Navigator.pop(context, {
              'requestType': _type,
              'requestedQuantityMl': num.parse(_qty.text.trim()),
              'willingToWait': _wait,
              if (_type == 'Inpatient') 'facility': _facility.text.trim(),
              if (_type == 'Inpatient') 'ward': _ward.text.trim(),
              if (num.tryParse(_weight.text.trim()) != null) 'weightKg': num.parse(_weight.text.trim()),
            });
          },
          child: const Text('Resubmit'),
        ),
      ],
    );
  }
}
