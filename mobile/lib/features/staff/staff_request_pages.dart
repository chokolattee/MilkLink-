import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';

const activeRequestStatuses = [
  'Submitted', 'UnderReview', 'ForCorrection', 'Approved', 'WaitingForMilkAvailability', 'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery',
];

/// Request card used by every staff list.
Widget staffRequestCard(BuildContext context, Map<String, dynamic> r) => RecordCard(
      title: '${r['requestNumber']}',
      subtitle: '${r['childName'] ?? ''} Â· ${r['recipientName'] ?? ''}',
      status: requestLabel(r['status']),
      lines: [
        (Icons.event, '${r['requestType']}${r['facility'] != null ? ' Â· ${r['facility']}' : ''} Â· ${day(r['requestDate'])}'),
        (Icons.local_drink_outlined,
            'Requested ${ml(r['requestedQuantityMl'])}${r['approvedQuantityMl'] == null ? '' : ' Â· approved ${ml(r['approvedQuantityMl'])}'}'),
      ],
      onTap: () => milkLinkGo(context, '/app/requests/${r['_id']}'),
    );

/// Which slice of requests a staff list shows.
enum RequestView { active, history, dispensing, deliveries }

/// Status filter choices and the default status for each view.
const requestViewStatuses = <RequestView, (List<String>, String?)>{
  RequestView.active: (activeRequestStatuses, null),
  RequestView.history: (closedRequestStatuses, 'Completed'),
  RequestView.dispensing: (['ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery', 'Completed'], 'ReadyForRelease'),
  RequestView.deliveries: (['ForPickupOrDelivery', 'Completed'], null),
};

/// Staff milk requests. Server-side search, filters and paging. Deliveries
/// always show only the requests assigned to the signed-in courier.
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
    fixed: {if (widget.view == RequestView.deliveries) 'courierMe': 'true'},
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
      emptyMessage: switch (widget.view) {
        RequestView.history => 'No closed requests.',
        RequestView.deliveries => 'No deliveries are assigned to you.',
        _ => 'No requests match.',
      },
      header: [
        if (_available != null) Inset(InfoBanner('Released milk available for allocation: ${formatMl(_available)}', icon: Icons.local_drink_outlined)),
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
      itemBuilder: staffRequestCard,
    );
  }
}

/// One request for staff: validation, summary, progress, documents and
/// history, with the actions the user's permissions allow at the current status.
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

  Future<void> _withReason(String path, String title, Future<void> Function() reload,
      {String? action, String message = 'This is recorded in the request history and the family is notified.', bool destructive = false}) async {
    final reason = await showReasonSheet(context, title: title, message: message, confirm: title, destructive: destructive);
    if (reason == null) return;
    await _run(() => _api.post('$_base/$path', body: {if (action != null) 'action': action, 'reason': reason}), 'Saved.', reload);
  }

  Future<Map<String, dynamic>?> _sheet(Widget child) => showModalBottomSheet<Map<String, dynamic>>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => child,
      );

  Future<void> _approve(Map<String, dynamic> r, Map<String, dynamic>? val, Future<void> Function() reload) async {
    final body = await _sheet(_ApproveSheet(request: r, validation: val));
    if (body != null) await _run(() => _api.post('$_base/review', body: body), 'Request approved.', reload);
  }

  Future<void> _allocate(Future<void> Function() reload) async {
    try {
      final s = mapOf((await _api.get('$_base/allocation-suggestion')).data);
      if (!mounted) return;
      final items = await showModalBottomSheet<List<Map<String, dynamic>>>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _AllocateSheet(suggestion: s),
      );
      if (items != null) await _run(() => _api.post('$_base/allocate', body: {'items': items}), 'Bottles allocated.', reload);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  Future<void> _dispense(Future<void> Function() reload) async {
    var couriers = const <Map<String, dynamic>>[];
    try {
      couriers = asMaps((await _api.get('/requests/couriers')).data);
    } catch (_) {
      // The courier list is optional.
    }
    if (!mounted) return;
    final body = await _sheet(_DispenseSheet(couriers: couriers));
    if (body != null) await _run(() => _api.post('$_base/dispense', body: body), 'Milk dispensed.', reload);
  }

  Future<void> _complete(Map<String, dynamic> r, Future<void> Function() reload) async {
    final body = await _sheet(_CompleteSheet(request: r));
    if (body != null) await _run(() => _api.post('$_base/complete', body: body), 'Hand-over completed.', reload);
  }

  Future<void> _attach(String kind, Future<void> Function() reload) async {
    final f = await pickDocument(context);
    if (f == null) return;
    await _run(() => _api.multipart('$_base/documents', fields: {'kind': kind}, files: [f]), 'Document attached.', reload);
  }

  /// Actions allowed for this user at the request's status: (label, icon, primary, destructive, run).
  List<(String, IconData, bool, bool, VoidCallback)> _actions(Map<String, dynamic> r, Map<String, dynamic>? val, Future<void> Function() reload) {
    final st = '${r['status']}';
    final review = _u.can(['requests.manage']);
    final inv = _u.can(['inventory.manage']);
    final release = _u.can(['inventory.manage', 'delivery.manage']);
    return [
      if (review && st == 'Submitted')
        ('Start review', Icons.rate_review_outlined, false, false, () => _run(() => _api.post('$_base/review', body: {'action': 'startReview'}), 'Review started.', reload)),
      if (review && (st == 'Submitted' || st == 'UnderReview')) ...[
        ('Approve', Icons.check, true, false, () => _approve(r, val, reload)),
        ('Return for correction', Icons.undo, false, false, () => _withReason('review', 'Return for correction', reload, action: 'correction')),
        ('Reject', Icons.block, false, true, () => _withReason('review', 'Reject request', reload, action: 'reject', destructive: true)),
      ],
      if (review && st == 'WaitingForMilkAvailability') ...[
        ('Check availability', Icons.refresh, true, false, () => _run(() => _api.post('$_base/recheck'), 'Availability checked.', reload)),
        ('Reject', Icons.block, false, true, () => _withReason('review', 'Reject request', reload, action: 'reject', destructive: true)),
      ],
      if (inv && st == 'Approved') ('Allocate bottles', Icons.playlist_add_check, true, false, () => _allocate(reload)),
      if (inv && st == 'ForPreparation') ('Mark prepared', Icons.inventory_outlined, true, false, () => _run(() => _api.post('$_base/prepare'), 'Marked prepared.', reload)),
      if (inv && (st == 'ForPreparation' || st == 'ReadyForRelease'))
        ('Release allocation', Icons.remove_circle_outline, false, false,
            () => _withReason('deallocate', 'Release allocation', reload, message: 'The bottles return to available stock.')),
      if (release && st == 'ReadyForRelease') ('Dispense', Icons.outbox_outlined, true, false, () => _dispense(reload)),
      if (release && st == 'ForPickupOrDelivery') ('Complete hand-over', Icons.task_alt, true, false, () => _complete(r, reload)),
      if (!closedRequestStatuses.contains(st) && st != 'ForPickupOrDelivery')
        ('Cancel request', Icons.cancel_outlined, false, true, () => _withReason('cancel', 'Cancel request', reload, destructive: true)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final staffReview = _u.can(['requests.manage']);
    return MobileAsync<(Map<String, dynamic>, Map<String, dynamic>?, num?)>(
      load: () async {
        final r = mapOf((await _api.get(_base)).data);
        Map<String, dynamic>? val;
        num? stock;
        if (staffReview) val = mapOf((await _api.get('$_base/validation')).data);
        try {
          stock = mapOf((await _api.get('/requests/stock')).data)['availableMl'] as num?;
        } catch (_) {}
        return (r, val, stock);
      },
      builder: (context, data, reload) {
        final (r, val, stock) = data;
        final st = '${r['status']}';
        final patient = mapOf(r['patientSnapshot']);
        final assess = mapOf(r['assessmentSnapshot']);
        final disp = mapOf(r['dispensing']);
        final delivery = mapOf(disp['deliveryDetails']);
        final docs = mapOf(r['documents']);
        final open = !closedRequestStatuses.contains(st);
        final actions = _actions(r, val, reload);
        final primary = actions.where((a) => a.$3).toList();
        final others = actions.where((a) => !a.$3).toList();
        return [
          if (_busy) const LinearProgressIndicator(),
          Inset(Row(children: [
            Expanded(child: Text('${r['requestNumber']}', style: Theme.of(context).textTheme.titleLarge)),
            StatusBadge(requestLabel(st)),
          ])),
          Inset(Text('${r['requestType']} Â· ${day(r['requestDate'])} Â· ${r['childName']}', style: Theme.of(context).textTheme.bodySmall)),
          if (val != null) ...[
            for (final m in (val['blocking'] as List?) ?? const []) Inset(ErrorBanner('$m')),
            for (final m in (val['warnings'] as List?) ?? const []) Inset(InfoBanner('$m', icon: Icons.warning_amber, color: MilkLinkColors.warning)),
          ],
          if (st == 'WaitingForMilkAvailability')
            const Inset(InfoBanner('Waiting for milk to become available because the family chose to wait.', icon: Icons.hourglass_bottom)),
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
            title: 'Request',
            child: FactList([
              ('Requested', ml(r['requestedQuantityMl'])),
              ('Approved', ml(r['approvedQuantityMl'])),
              ('Dispensed', ml(disp['dispensedQuantityMl'])),
              ('Willing to wait', r['willingToWait'] == true ? 'Yes' : 'No'),
              ('Child', '${r['childName']}'),
              ('Parent / guardian', '${r['recipientName']}'),
              if (r['facility'] != null) ('Facility and ward', '${r['facility']} Â· ${r['ward'] ?? ''}'),
              ('Age at request', patient['ageDays'] == null ? null : '${patient['ageDays']} days'),
              ('Weight', patient['weightKg'] == null ? null : '${patient['weightKg']} kg'),
              ('Diagnosis', patient['diagnosis']?.toString()),
              ('Reviewer note', mapOf(r['approval'])['decisionReason']?.toString()),
            ]),
          ),
          SectionCard(
            title: 'Assessment at request',
            child: assess.isEmpty
                ? const Text('No assessment was on record when this request was made.')
                : FactList([
                    ('Assessed quantity', ml(assess['assessedQuantityMl'])),
                    ('Period', '${day(assess['periodStart'])} to ${day(assess['periodEnd'])}'),
                    ('Notes', assess['notes']?.toString()),
                  ]),
          ),
          if (stock != null) SectionCard(title: 'Inventory availability', child: Text('Released milk available for allocation: ${formatMl(stock)}')),
          SectionCard(title: 'Progress', child: ProgressTimeline(requestTimeline(r))),
          if (disp['method'] != null)
            SectionCard(
              title: 'Release and hand-over',
              child: FactList([
                ('Method', '${disp['method']}'),
                ('Released', when(disp['releaseDate'])),
                ('Received by', disp['receivingPerson']?.toString()),
                ('Delivery address', delivery['address']?.toString()),
                ('Courier', mapOf(delivery['courier'])['fullName']?.toString()),
                ('Delivered', when(delivery['deliveredAt'])),
                ('Acknowledged by', delivery['acknowledgedBy']?.toString()),
                ('Completed', when(disp['completedAt'])),
              ]),
            ),
          if (asMaps(r['allocations']).isNotEmpty)
            SectionCard(
              title: 'Allocated bottles',
              child: Column(children: [
                for (final a in asMaps(r['allocations']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.local_drink_outlined),
                    title: Text('${mapOf(a['inventory'])['inventoryCode'] ?? ''} Â· batch ${mapOf(a['batch'])['batchNumber'] ?? 'â€”'}'),
                    subtitle: Text('${mapOf(a['inventory'])['facility'] ?? ''} / ${mapOf(a['inventory'])['storageUnit'] ?? ''} Â· '
                        'expires ${day(mapOf(a['inventory'])['expirationDate'])}'),
                    trailing: Text(ml(a['quantityMl'])),
                  ),
              ]),
            ),
          SectionCard(
            title: 'Supporting documents',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final e in requestDocumentKinds.entries) ...[
                Row(children: [
                  Expanded(child: Text(e.value, style: Theme.of(context).textTheme.titleSmall)),
                  if (open && staffReview)
                    TextButton.icon(onPressed: _busy ? null : () => _attach(e.key, reload), icon: const Icon(Icons.upload_file, size: 18), label: const Text('Attach')),
                ]),
                DocumentTiles(api: _api, files: asMaps(docs[e.key]), emptyText: 'None attached.'),
                const SizedBox(height: 8),
              ],
            ]),
          ),
          SectionCard(
            title: 'Review history',
            child: Column(children: [
              for (final h in asMaps(r['statusHistory']).reversed)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${h['from'] == null ? '' : '${requestLabel(h['from'])} to '}${requestLabel(h['to'])}'),
                  subtitle: Text([when(h['at']), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' Â· ')),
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

/// The approved quantity may not exceed the assessed quantity.
String? approvedQuantityError(String text, num? assessed) {
  final n = num.tryParse(text.trim());
  if (n == null || n <= 0) return 'Enter the approved quantity';
  if (assessed != null && n > assessed) return 'Cannot be more than the assessed ${formatMl(assessed)}';
  return null;
}

class _ApproveSheet extends StatefulWidget {
  const _ApproveSheet({required this.request, this.validation});
  final Map<String, dynamic> request;
  final Map<String, dynamic>? validation;

  @override
  State<_ApproveSheet> createState() => _ApproveSheetState();
}

class _ApproveSheetState extends State<_ApproveSheet> {
  late final _qty = TextEditingController(text: '${widget.request['requestedQuantityMl']}');
  final _note = TextEditingController();
  final _form = GlobalKey<FormState>();

  num? get _assessed => mapOf(mapOf(widget.validation)['assessment'])['assessedQuantityMl'] as num?;

  @override
  void dispose() {
    _qty.dispose();
    _note.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: _SheetFrame(
        title: 'Approve ${widget.request['requestNumber']}',
        confirm: 'Approve',
        onConfirm: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(context, <String, dynamic>{
            'action': 'approve',
            'approvedQuantityMl': num.parse(_qty.text.trim()),
            if (_note.text.trim().isNotEmpty) 'reason': _note.text.trim(),
          });
        },
        children: [
          Text('Requested: ${formatMl(widget.request['requestedQuantityMl'])}${_assessed == null ? '' : ' Â· Assessed: ${formatMl(_assessed)}'}'),
          const SizedBox(height: 12),
          TextFormField(
            controller: _qty,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Approved quantity (mL)'),
            validator: (v) => approvedQuantityError(v ?? '', _assessed),
          ),
          TextFormField(controller: _note, maxLength: 2000, decoration: const InputDecoration(labelText: 'Note (optional)')),
        ],
      ),
    );
  }
}

class _AllocateSheet extends StatefulWidget {
  const _AllocateSheet({required this.suggestion});
  final Map<String, dynamic> suggestion;

  @override
  State<_AllocateSheet> createState() => _AllocateSheetState();
}

class _AllocateSheetState extends State<_AllocateSheet> {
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
    final short = widget.suggestion['shortMl'] as num? ?? 0;
    return _SheetFrame(
      title: 'Allocate bottles',
      confirm: 'Allocate ${formatMl(_total)}',
      onConfirm: _total <= 0
          ? null
          : () {
              final items = <Map<String, dynamic>>[];
              _qty.forEach((id, c) {
                final q = num.tryParse(c.text.trim());
                if (q != null && q > 0) items.add({'inventoryId': id, 'quantityMl': q});
              });
              Navigator.pop(context, items);
            },
      children: [
        const InfoBanner('Suggested by earliest expiry first. Adjust the amounts if needed.'),
        if (short > 0) ErrorBanner('Available stock is short by ${formatMl(short)}.'),
        for (final b in asMaps(widget.suggestion['bottles']))
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${b['inventoryCode']}', style: Theme.of(context).textTheme.titleSmall),
                  Text('${b['facility'] ?? ''} / ${b['storageUnit'] ?? ''}', style: Theme.of(context).textTheme.bodySmall),
                  Text('Expires ${day(b['expirationDate'])} Â· ${ml(b['availableMl'])} available', style: Theme.of(context).textTheme.bodySmall),
                ]),
              ),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _qty['${b['_id']}'],
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.right,
                  decoration: const InputDecoration(labelText: 'mL', isDense: true),
                ),
              ),
            ]),
          ),
      ],
    );
  }
}

class _DispenseSheet extends StatefulWidget {
  const _DispenseSheet({required this.couriers});
  final List<Map<String, dynamic>> couriers;

  @override
  State<_DispenseSheet> createState() => _DispenseSheetState();
}

class _DispenseSheetState extends State<_DispenseSheet> {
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
    return _SheetFrame(
      title: 'Dispense milk',
      confirm: 'Dispense',
      onConfirm: _valid
          ? () => Navigator.pop(context, <String, dynamic>{
                'method': _method,
                if (_person.text.trim().isNotEmpty) 'receivingPerson': _person.text.trim(),
                if (_method == 'Delivery') 'address': _address.text.trim(),
                if (_method == 'Delivery' && _courier != null) 'courierId': _courier,
              })
          : null,
      children: [
        const InfoBanner('Dispensing deducts the allocated milk from the bottles. This cannot be undone.', color: MilkLinkColors.warning),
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
        if (_method == 'Pickup')
          TextField(controller: _person, maxLength: 150, decoration: const InputDecoration(labelText: 'Person picking up (optional now)'))
        else ...[
          TextField(controller: _address, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Delivery address or ward *')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _courier,
            decoration: const InputDecoration(labelText: 'Courier (optional)'),
            items: [for (final c in widget.couriers) DropdownMenuItem(value: '${c['_id']}', child: Text('${c['fullName']}'))],
            onChanged: (v) => setState(() => _courier = v),
          ),
        ],
      ],
    );
  }
}

class _CompleteSheet extends StatefulWidget {
  const _CompleteSheet({required this.request});
  final Map<String, dynamic> request;

  @override
  State<_CompleteSheet> createState() => _CompleteSheetState();
}

class _CompleteSheetState extends State<_CompleteSheet> {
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
    return Form(
      key: _form,
      child: _SheetFrame(
        title: 'Complete hand-over',
        confirm: 'Complete',
        onConfirm: () {
          if (!_form.currentState!.validate()) return;
          Navigator.pop(context, <String, dynamic>{
            if (_recv.text.trim().isNotEmpty) 'receivingPerson': _recv.text.trim(),
            if (_ack.text.trim().isNotEmpty) 'acknowledgedBy': _ack.text.trim(),
          });
        },
        children: [
          TextFormField(controller: _recv, maxLength: 150, decoration: const InputDecoration(labelText: 'Received by (name)')),
          TextFormField(
            controller: _ack,
            maxLength: 150,
            decoration: InputDecoration(labelText: _inpatient ? 'Acknowledged by ward staff *' : 'Acknowledged by (optional)'),
            validator: (v) => _inpatient && (v ?? '').trim().isEmpty ? 'Inpatient requests need the ward staff acknowledgment' : null,
          ),
        ],
      ),
    );
  }
}
