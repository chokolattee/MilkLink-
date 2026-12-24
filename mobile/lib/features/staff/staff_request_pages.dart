import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';

const activeRequestStatuses = ['Pending', 'Reserved'];

String _days(dynamic n) => n == null ? '—' : '$n day${n == 1 ? '' : 's'}';

/// Request card used by every staff list.
/// With [auth], staff who may print get a batch label shortcut for requests
/// that have reserved batch volume.
Widget staffRequestCard(BuildContext context, Map<String, dynamic> r, {AuthController? auth}) {
  final batches = _batchesOf(r);
  final canPrint = auth != null && canPrintBatchLabel(auth.user!) && batches.isNotEmpty;
  return RecordCard(
    title: '${r['requestNumber']}',
    subtitle: '${r['childName'] ?? ''} · ${r['recipientName'] ?? ''}',
    status: requestLabel(r['status']),
    lines: [
      (Icons.event, 'Requested ${day(r['requestDate'])} · ${r['requestType']}'),
      (Icons.local_drink_outlined, '${ml(r['dailyVolumeMl'])} × ${_days(r['durationDays'])} = ${ml(r['requestedQuantityMl'])}'),
      if (batches.isNotEmpty) (Icons.science_outlined, 'Batch ${batches.values.map((n) => n ?? '—').join(', ')}'),
    ],
    onTap: () => milkLinkGo(context, '/app/requests/${r['_id']}'),
    onActions: canPrint ? () => _batchLabelSheet(context, auth.api, batches) : null,
  );
}

/// Batch id to batch number for a request's reserved batches.
Map<String, dynamic> _batchesOf(Map<String, dynamic> r) => {
      for (final a in asMaps(r['allocations']))
        if (a['batch'] != null) '${a['batch'] is Map ? (a['batch']['_id'] ?? a['batch']['id']) : a['batch']}': a['batchNumber'],
    };

/// A request can draw on several batches, so staff pick which label to print
/// (the same label as the batch details screen).
void _batchLabelSheet(BuildContext context, ApiClient api, Map<String, dynamic> batches) {
  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text('Print batch label', style: Theme.of(sheet).textTheme.titleMedium)),
          for (final e in batches.entries)
            ListTile(
              leading: const Icon(Icons.print_outlined),
              title: Text('Batch ${e.value ?? '—'}'),
              onTap: () {
                Navigator.pop(sheet);
                printBatchLabel(context, api, e.key);
              },
            ),
        ]),
      ),
    ),
  );
}

/// Which slice of requests a staff list shows.
enum RequestView { active, history, dispensing }

/// Status filter choices and the default status for each view.
const requestViewStatuses = <RequestView, (List<String>, String?)>{
  RequestView.active: (activeRequestStatuses, null),
  RequestView.history: (closedRequestStatuses, 'Done'),
  RequestView.dispensing: (['Reserved', 'Done'], 'Reserved'),
};

/// Staff milk requests. Server-side search, filters and paging.
class StaffRequestsMobile extends StatefulWidget {
  const StaffRequestsMobile({super.key, required this.auth, bool history = false, RequestView? view, this.status})
      : view = view ?? (history ? RequestView.history : RequestView.active);
  final AuthController auth;
  final RequestView view;
  final String? status;

  bool get history => view == RequestView.history;

  @override
  State<StaffRequestsMobile> createState() => _StaffRequestsMobileState();
}

class _StaffRequestsMobileState extends State<StaffRequestsMobile> {
  late final MobileListQuery _q = MobileListQuery.get(
    widget.auth.api,
    '/requests',
    sortKey: 'requestDate',
    filters: {
      if ((widget.status ?? requestViewStatuses[widget.view]!.$2) != null) 'status': widget.status ?? requestViewStatuses[widget.view]!.$2!,
    },
  );
  num? _available;

  @override
  void initState() {
    super.initState();
    if (!widget.history) {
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

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Request number, recipient or child',
      emptyMessage: widget.view == RequestView.history ? 'No closed requests.' : 'No requests match.',
      header: [
        if (_available != null) Inset(InfoBanner('Released milk available for reservation: ${formatMl(_available)}', icon: Icons.local_drink_outlined)),
      ],
      filters: [
        MobileFilter('status', 'Status', requestViewStatuses[widget.view]!.$1, labels: requestStatusLabels),
        const MobileFilter('requestType', 'Request type', ['Inpatient', 'Outpatient']),
      ],
      sorts: const [
        MobileSort('requestDate', 'Newest first'),
        MobileSort('requestDate', 'Oldest first', ascending: true),
        MobileSort('childName', 'Child name', ascending: true),
      ],
      itemBuilder: (context, r) => staffRequestCard(context, r, auth: widget.auth),
    );
  }
}

/// One request for staff: review data, documents, reserved batches, dispensing
/// history and progress. Only Admin and SuperAdmin get the processing actions;
/// the backend checks the role again.
class StaffRequestDetailMobile extends StatefulWidget {
  const StaffRequestDetailMobile({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<StaffRequestDetailMobile> createState() => _StaffRequestDetailMobileState();
}

class _StaffRequestDetailMobileState extends State<StaffRequestDetailMobile> {
  bool _busy = false;

  ApiClient get _api => widget.auth.api;
  AppUser get _u => widget.auth.user!;
  String get _base => '/requests/${widget.id}';

  Future<void> _run(Future<void> Function() call, String done, Future<void> Function() reload) async {
    setState(() => _busy = true);
    await runAction(context, call, done, reload: reload);
    if (mounted) setState(() => _busy = false);
  }

  Future<T?> _sheet<T>(Widget child) => showModalBottomSheet<T>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => child,
      );

  Future<void> _cancel(Future<void> Function() reload) async {
    final reason = await showReasonSheet(context,
        title: 'Cancel request',
        message: 'Reserved volume that was not dispensed returns to its batches. The family is notified.',
        confirm: 'Cancel request',
        destructive: true);
    if (reason == null) return;
    await _run(() => _api.post('$_base/cancel', body: {'reason': reason}), 'Request canceled.', reload);
  }

  Future<void> _reserve(Map<String, dynamic> r, Future<void> Function() reload) async {
    try {
      final a = mapOf((await _api.get('$_base/availability')).data);
      if (!mounted) return;
      final body = await _sheet<Map<String, dynamic>>(_ReserveSheet(request: r, availability: a));
      if (body != null) await _run(() => _api.post('$_base/reserve', body: body), 'Milk reserved.', reload);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  Future<void> _dispense(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await _sheet<Map<String, dynamic>>(_DispenseSheet(request: r));
    if (body != null) await _run(() => _api.post('$_base/dispense', body: body), 'Dispensing recorded.', reload);
  }

  Future<void> _handover(Map<String, dynamic> r, Future<void> Function() reload) async {
    final out = await _sheet<_HandoverResult>(_HandoverSheet(request: r));
    if (out == null) return;
    await _run(
      () => _api.multipart('$_base/handover',
          fields: out.fields, files: [UploadFile(field: 'signature', filename: 'signature.png', bytes: out.signature, mimeType: 'image/png')]),
      'Hand-over signed. The request is Done.',
      reload,
    );
  }

  Future<void> _attach(String kind, Future<void> Function() reload) async {
    final f = await pickDocument(context);
    if (f == null) return;
    await _run(() => _api.multipart('$_base/documents', fields: {'kind': kind}, files: [f]), 'Document attached.', reload);
  }

  /// Actions at the request's status: (label, icon, primary, destructive, run).
  List<(String, IconData, bool, bool, VoidCallback)> _actions(Map<String, dynamic> r, Future<void> Function() reload) {
    if (!_u.canDo('dispensing', 'assign') && !_u.canDo('dispensing', 'edit') && !_u.canDo('requests', 'reject')) return const [];
    final st = '${r['status']}';
    final dispensed = mapOf(r['dispensing'])['releaseDate'] != null;
    return [
      if (st == 'Pending') ('Reserve milk', Icons.playlist_add_check, true, false, () => _reserve(r, reload)),
      if (st == 'Reserved' && !dispensed) ('Record dispensing', Icons.outbox_outlined, true, false, () => _dispense(r, reload)),
      if (st == 'Reserved' && dispensed) ('Hand-over and signature', Icons.draw_outlined, true, false, () => _handover(r, reload)),
      if (st == 'Pending' || st == 'Reserved') ('Cancel request', Icons.cancel_outlined, false, true, () => _cancel(reload)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return MobileAsync<(Map<String, dynamic>, Map<String, dynamic>?)>(
      load: () async {
        final r = mapOf((await _api.get(_base)).data);
        Map<String, dynamic>? rev;
        try {
          rev = mapOf((await _api.get('$_base/review')).data);
        } catch (_) {
          // Review data is supplementary.
        }
        return (r, rev);
      },
      builder: (context, data, reload) {
        final (r, rev) = data;
        final st = '${r['status']}';
        final patient = mapOf(r['patientSnapshot']);
        final assess = rev != null && rev['assessment'] is Map ? mapOf(rev['assessment']) : mapOf(r['assessmentSnapshot']);
        final rec = mapOf(rev?['recipient']);
        final child = mapOf(rec['child']);
        final disp = mapOf(r['dispensing']);
        final hand = mapOf(r['handover']);
        final cancel = mapOf(r['cancellation']);
        final reservation = mapOf(r['reservation']);
        final docs = mapOf(r['documents']);
        final pdf = hand['confirmationPdf'] is Map ? [mapOf(hand['confirmationPdf'])] : const <Map<String, dynamic>>[];
        String? who(dynamic u) => u is Map ? '${u['fullName']}' : null;
        final actions = _actions(r, reload);
        final primary = actions.where((a) => a.$3).toList();
        final others = actions.where((a) => !a.$3).toList();
        return [
          if (_busy) const LinearProgressIndicator(),
          Inset(Row(children: [
            Expanded(child: Text('${r['requestNumber']}', style: Theme.of(context).textTheme.titleLarge)),
            StatusBadge(requestLabel(st)),
          ])),
          Inset(Text('${r['requestType']} · ${day(r['requestDate'])} · ${r['childName']}', style: Theme.of(context).textTheme.bodySmall)),
          if (rev != null && st == 'Pending')
            for (final m in (rev['notes'] as List?) ?? const []) Inset(InfoBanner('$m', icon: Icons.warning_amber, color: MilkLinkColors.warning)),
          if (st == 'Canceled')
            Inset(InfoBanner('Canceled${who(cancel['canceledBy']) == null ? '' : ' by ${who(cancel['canceledBy'])}'} on ${when(cancel['canceledAt'])}: '
                '${cancel['reason'] ?? '—'}', icon: Icons.cancel_outlined, color: MilkLinkColors.error)),
          for (final a in primary)
            Inset(FilledButton.icon(style: wideButton, onPressed: _busy ? null : a.$5, icon: Icon(a.$2), label: Text(a.$1))),
          if (others.isNotEmpty)
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              icon: const Icon(Icons.more_horiz),
              label: const Text('More actions'),
              onPressed: _busy
                  ? null
                  : () async {
                      final pick = await showActionSheet<int>(context, title: 'Request ${r['requestNumber']}', actions: [
                        for (var i = 0; i < others.length; i++) SheetAction(i, others[i].$1, others[i].$2, destructive: others[i].$4),
                      ]);
                      if (pick != null) others[pick].$5();
                    },
            )),
          SectionCard(
            title: 'Request and medical information',
            child: FactList([
              ('Per day', ml(r['dailyVolumeMl'])),
              ('Duration', _days(r['durationDays'])),
              ('Total requested', ml(r['requestedQuantityMl'])),
              ('Reserved', ml(reservation['reservedQuantityMl'])),
              ('Dispensed', ml(disp['dispensedQuantityMl'])),
              if (r['facility'] != null) ('Facility and ward', '${r['facility']} · ${r['ward'] ?? ''}'),
              ('Age at request', patient['ageDays'] == null ? null : '${patient['ageDays']} days'),
              ('Weight', patient['weightKg'] == null ? null : '${patient['weightKg']} kg'),
              ('Diagnosis', patient['diagnosis']?.toString()),
              ('Notes', r['notes']?.toString()),
              ('Requested by', who(r['requestedBy'])),
            ]),
          ),
          SectionCard(
            title: 'Recipient and child',
            child: FactList([
              ('Recipient code', rec['recipientCode']?.toString()),
              ('Parent / guardian', '${r['recipientName']}'),
              ('Child', child['name']?.toString() ?? '${r['childName']}'),
              ('Date of birth', child['dateOfBirth'] == null ? null : day(child['dateOfBirth'])),
              ('Application', rev?['applicationReference']?.toString()),
            ]),
          ),
          SectionCard(
            title: 'Milk assessment',
            child: assess.isEmpty
                ? const Text('No assessment is on record.')
                : FactList([
                    if (assess['volume'] != null) ('Requirement', milkRequirementText(assess)),
                    if (assess['frequency'] != null) ('Frequency', milkFrequencyLabels['${assess['frequency']}'] ?? '${assess['frequency']}'),
                    if (assess['dailyVolumeMl'] != null) ('Per day', ml(assess['dailyVolumeMl'])),
                    ('Total assessed', ml(assess['assessedQuantityMl'])),
                    ('Period', '${day(assess['periodStart'])} to ${day(assess['periodEnd'])}'),
                    if (rev != null) ('Current', rev['assessmentCurrent'] == true ? 'Yes' : 'No'),
                    ('Notes', assess['notes']?.toString()),
                  ]),
          ),
          if (rev != null && st == 'Pending')
            SectionCard(
              title: 'Inventory availability',
              child: Text('Released milk available now: ${formatMl(rev['availableMl'])}'
                  '${(rev['shortMl'] as num? ?? 0) > 0 ? '\nShort by ${formatMl(rev['shortMl'])}' : ''}'),
            ),
          SectionCard(title: 'Progress', child: ProgressTimeline(requestTimeline(r))),
          if (asMaps(r['allocations']).isNotEmpty)
            SectionCard(
              title: 'Reserved batches',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                // One label per reserved batch (same label as the batch details screen).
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
          if (reservation['reservedAt'] != null)
            SectionCard(
              title: 'Dispensing history',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                FactList([
                  ('Reserved', '${when(reservation['reservedAt'])}${who(reservation['reservedBy']) == null ? '' : ' · ${who(reservation['reservedBy'])}'}'),
                  ('Released', disp['releaseDate'] == null ? null : '${when(disp['releaseDate'])} · ${disp['method'] ?? ''}'),
                  ('Released by', who(disp['dispensedBy'])),
                  ('Received by', hand['receivedByName'] == null ? null : '${hand['receivedByName']} (${hand['relationship'] ?? '—'})'),
                  ('Quantity received', hand['quantityReceivedMl'] == null ? null : ml(hand['quantityReceivedMl'])),
                  ('Handed over', hand['handedOverAt'] == null ? null : when(hand['handedOverAt'])),
                ]),
                if (pdf.isNotEmpty) DocumentTiles(api: _api, files: pdf, emptyText: ''),
              ]),
            ),
          SectionCard(
            title: 'Supporting documents',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final e in requestDocumentKinds.entries) ...[
                Row(children: [
                  Expanded(child: Text(e.value, style: Theme.of(context).textTheme.titleSmall)),
                  if (st == 'Pending' && _u.can(['requests.manage']))
                    TextButton.icon(onPressed: _busy ? null : () => _attach(e.key, reload), icon: const Icon(Icons.upload_file, size: 18), label: const Text('Attach')),
                ]),
                DocumentTiles(api: _api, files: asMaps(docs[e.key]), emptyText: 'None attached.'),
                const SizedBox(height: 8),
              ],
            ]),
          ),
          SectionCard(
            title: 'Status history',
            child: Column(children: [
              for (final h in asMaps(r['statusHistory']).reversed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${h['from'] == null ? '' : '${requestLabel(h['from'])} to '}${requestLabel(h['to'])}'),
                  subtitle: Text([when(h['at']), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · ')),
                ),
            ]),
          ),
        ];
      },
    );
  }
}

/// Bottom-sheet frame: title, content, and one full-width confirm button.
class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.children, required this.confirm, required this.onConfirm});
  final String title;
  final List<Widget> children;
  final String confirm;
  final VoidCallback? onConfirm;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...children,
            const SizedBox(height: 12),
            FilledButton(style: wideButton, onPressed: onConfirm, child: Text(confirm)),
          ]),
        ),
      ),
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

/// Approved, unexpired Stage D batches with volume left. Staff enter the mL to
/// take from each; the total must equal the request. The server re-checks.
class _ReserveSheet extends StatefulWidget {
  const _ReserveSheet({required this.request, required this.availability});
  final Map<String, dynamic> request;
  final Map<String, dynamic> availability;

  @override
  State<_ReserveSheet> createState() => _ReserveSheetState();
}

class _ReserveSheetState extends State<_ReserveSheet> {
  final Map<String, TextEditingController> _qty = {};

  late final List<Map<String, dynamic>> _batches = asMaps(widget.availability['batches']);

  num get _requested => (widget.availability['requestedQuantityMl'] as num?) ?? (widget.request['requestedQuantityMl'] as num? ?? 0);

  TextEditingController _ctl(String id) => _qty.putIfAbsent(id, TextEditingController.new);

  Map<String, num> get _picks => {
        for (final b in _batches)
          if ((num.tryParse(_ctl('${b['batchId']}').text.trim()) ?? 0) > 0) '${b['batchId']}': num.parse(_ctl('${b['batchId']}').text.trim()),
      };

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  /// Fills batches in list order (soonest expiry first) up to the request.
  void _autofill() {
    var left = _requested;
    setState(() {
      for (final b in _batches) {
        final avail = (b['availableMl'] as num?) ?? 0;
        final take = left <= 0 ? 0 : (left < avail ? left : avail);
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
    final errors = reservationErrors(picks, {for (final b in _batches) '${b['batchId']}': (b['availableMl'] as num?) ?? 0}, _requested);
    final selected = picks.values.fold<num>(0, (s, v) => s + v);
    return _SheetFrame(
      title: 'Reserve milk',
      confirm: 'Confirm reservation (${formatMl(selected)})',
      onConfirm: errors.isNotEmpty
          ? null
          : () => Navigator.pop(context, <String, dynamic>{
                'allocations': [for (final e in picks.entries) {'batchId': e.key, 'quantityMl': e.value}],
              }),
      children: [
        Text('Total requested: ${formatMl(_requested)} (${ml(widget.availability['dailyVolumeMl'])} × ${_days(widget.availability['durationDays'])})'),
        Text('Available in Stage D: ${formatMl(widget.availability['availableMl'])}', style: theme.textTheme.bodySmall),
        if (stockShort > 0) ErrorBanner('Stage D milk is short by ${formatMl(stockShort)}. The request stays Pending.'),
        if (_batches.isEmpty)
          const Text('No approved, unexpired Stage D batch has volume left.')
        else
          Align(
            alignment: Alignment.centerRight,
            child: TextButton.icon(onPressed: _autofill, icon: const Icon(Icons.auto_fix_high, size: 18), label: const Text('Fill from soonest-expiring')),
          ),
        for (final b in _batches)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Batch ${b['batchNumber']}', style: theme.textTheme.titleSmall),
                  Text('${ml(b['availableMl'])} left · ${b['donationCount'] ?? '—'} donation(s) · ${b['storageUnit'] ?? '—'} · expires ${day(b['expirationDate'])}',
                      style: theme.textTheme.bodySmall),
                ]),
              ),
              SizedBox(
                width: 96,
                child: TextField(
                  controller: _ctl('${b['batchId']}'),
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(isDense: true, labelText: 'mL'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
            ]),
          ),
        const SizedBox(height: 12),
        Text('Selected ${formatMl(selected)} of ${formatMl(_requested)}', style: theme.textTheme.titleSmall),
        if (picks.isNotEmpty) for (final e in errors) Text(e, style: const TextStyle(color: MilkLinkColors.error)),
      ],
    );
  }
}

/// Records the actual release: quantity, method, date and time.
class _DispenseSheet extends StatefulWidget {
  const _DispenseSheet({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_DispenseSheet> createState() => _DispenseSheetState();
}

class _DispenseSheetState extends State<_DispenseSheet> {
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
    Navigator.pop(context, <String, dynamic>{
      'dispensedQuantityMl': q,
      'method': _method,
      'releasedAt': _at.toUtc().toIso8601String(),
      if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return _SheetFrame(
      title: 'Record dispensing',
      confirm: 'Record dispensing',
      onConfirm: _save,
      children: [
        if (_error != null) ErrorBanner(_error!),
        Text('Reserved: ${formatMl(_reserved)}'),
        const SizedBox(height: 8),
        const InfoBanner('The released volume is taken from the reserved batches; reserved volume not released returns to them. '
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
      ],
    );
  }
}

typedef _HandoverResult = ({Map<String, String> fields, Uint8List signature});

/// Physical hand-over with a fresh signature from the receiver.
class _HandoverSheet extends StatefulWidget {
  const _HandoverSheet({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_HandoverSheet> createState() => _HandoverSheetState();
}

class _HandoverSheetState extends State<_HandoverSheet> {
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
    return _SheetFrame(
      title: 'Hand-over and signature',
      confirm: 'Save signature and complete',
      onConfirm: _saving ? null : _save,
      children: [
        if (_error != null) ErrorBanner(_error!),
        Text('Dispensed: ${formatMl(_dispensed)}'),
        const SizedBox(height: 12),
        TextField(controller: _name, maxLength: 150, decoration: const InputDecoration(labelText: 'Full name of receiver *')),
        TextField(controller: _relationship, maxLength: 100, decoration: const InputDecoration(labelText: 'Relationship to the patient')),
        TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Quantity received (mL) *')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final d = await _pickDateTime(context, _at);
            if (d != null) setState(() => _at = d);
          },
          icon: const Icon(Icons.schedule),
          label: Text('Handed over ${formatDateTime(_at)}'),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: Text('Signature of receiver *', style: Theme.of(context).textTheme.titleSmall)),
          TextButton.icon(onPressed: _saving ? null : _pad.clear, icon: const Icon(Icons.clear), label: const Text('Clear')),
        ]),
        SignaturePad(controller: _pad),
        const SizedBox(height: 12),
        TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
      ],
    );
  }
}
