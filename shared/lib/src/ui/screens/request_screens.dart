import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

const requestStatusLabels = {
  'Submitted': 'Submitted',
  'UnderReview': 'Under review',
  'ForCorrection': 'For correction',
  'Approved': 'Approved',
  'WaitingForMilkAvailability': 'Waiting for milk',
  'ForPreparation': 'For preparation',
  'ReadyForRelease': 'Ready for release',
  'ForPickupOrDelivery': 'For pickup or delivery',
  'Completed': 'Completed',
  'Rejected': 'Rejected',
  'Cancelled': 'Cancelled',
};

const closedRequestStatuses = ['Completed', 'Rejected', 'Cancelled'];

/// Statuses in which the family may still cancel (before milk is prepared).
const recipientCancellable = ['Submitted', 'UnderReview', 'ForCorrection', 'WaitingForMilkAvailability', 'Approved'];

String requestLabel(dynamic s) => requestStatusLabels['$s'] ?? '$s';

/// Inpatient requests need a facility and ward. Mirrors the backend validator.
String? requestFormError({required String type, required String quantity, String facility = '', String ward = ''}) {
  final q = num.tryParse(quantity.trim());
  if (q == null || q <= 0) return 'Enter the requested quantity in mL';
  if (type == 'Inpatient' && (facility.trim().isEmpty || ward.trim().isEmpty)) return 'Inpatient requests need the facility and ward';
  return null;
}

Future<void> _upload(BuildContext context, ApiClient api, String requestId, String kind, VoidCallback done) async {
  const mimes = {'pdf': 'application/pdf', 'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp'};
  final f = await FilePicker.pickFile(type: FileType.custom, allowedExtensions: mimes.keys.toList());
  if (f == null) return;
  final mime = mimes[(f.extension ?? '').toLowerCase()];
  final size = f.lengthSync() ?? await f.length() ?? 0;
  if (!context.mounted) return;
  if (mime == null || size > 10 * 1024 * 1024) {
    showSnack(context, 'Use a PDF, JPG, PNG or WEBP file up to 10 MB.');
    return;
  }
  try {
    await api.multipart('/requests/$requestId/documents',
        fields: {'kind': kind}, files: [UploadFile(field: 'file', filename: f.name, bytes: await f.readAsBytes(), mimeType: mime)]);
    if (context.mounted) showSnack(context, 'Document attached.');
    done();
  } catch (e) {
    if (context.mounted) showSnack(context, errorText(e));
  }
}

/// Recipient portal: request milk and follow requests.
class MyRequestsScreen extends StatefulWidget {
  const MyRequestsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MyRequestsScreen> createState() => _MyRequestsScreenState();
}

class _MyRequestsScreenState extends State<MyRequestsScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/requests/mine');
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _new() async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const RequestFormDialog());
    if (body == null) return;
    try {
      final key = body.remove('_key') as String;
      await widget.auth.api.post('/requests', body: body, headers: {'Idempotency-Key': key});
      if (mounted) showSnack(context, 'Request submitted. Please attach the prescription.');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasOpen = _items.any((r) => !closedRequestStatuses.contains(r['status']));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: Text('My milk requests', style: Theme.of(context).textTheme.headlineMedium)),
          ElevatedButton.icon(onPressed: hasOpen || _loading ? null : _new, icon: const Icon(Icons.add), label: const Text('Request milk')),
        ]),
        if (hasOpen) const InfoBanner('You can have one open request at a time.'),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ErrorBanner(_error!),
        if (!_loading && _items.isEmpty) const EmptyState('No requests yet.'),
        ..._items.map((r) => Card(
              child: ListTile(
                title: Text('${r['requestNumber']} · ${formatMl(r['requestedQuantityMl'])}'),
                subtitle: Text('${r['requestType']} · ${formatDate(parseDate(r['requestDate']))}'
                    '${r['approvedQuantityMl'] != null ? ' · approved ${formatMl(r['approvedQuantityMl'])}' : ''}'),
                trailing: StatusBadge(requestLabel(r['status'])),
                onTap: () => context.go('/app/requests/${r['_id']}'),
              ),
            )),
      ]),
    );
  }
}

/// New request, or correction of an existing one.
class RequestFormDialog extends StatefulWidget {
  const RequestFormDialog({super.key, this.initial});
  final Map<String, dynamic>? initial;

  @override
  State<RequestFormDialog> createState() => _RequestFormDialogState();
}

class _RequestFormDialogState extends State<RequestFormDialog> {
  final _key = uuidV4();
  late String _type = '${widget.initial?['requestType'] ?? 'Outpatient'}';
  late final _qty = TextEditingController(text: widget.initial?['requestedQuantityMl']?.toString() ?? '');
  late final _facility = TextEditingController(text: widget.initial?['facility']?.toString() ?? '');
  late final _ward = TextEditingController(text: widget.initial?['ward']?.toString() ?? '');
  late final _weight = TextEditingController(text: (widget.initial?['patientSnapshot'] as Map?)?['weightKg']?.toString() ?? '');
  late bool _wait = widget.initial?['willingToWait'] == true;
  String? _error;

  @override
  void dispose() {
    for (final c in [_qty, _facility, _ward, _weight]) {
      c.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final err = requestFormError(type: _type, quantity: _qty.text, facility: _facility.text, ward: _ward.text);
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    Navigator.pop(context, {
      if (widget.initial == null) '_key': _key,
      'requestType': _type,
      'requestedQuantityMl': num.parse(_qty.text.trim()),
      'willingToWait': _wait,
      if (_facility.text.trim().isNotEmpty) 'facility': _facility.text.trim(),
      if (_ward.text.trim().isNotEmpty) 'ward': _ward.text.trim(),
      if (num.tryParse(_weight.text.trim()) != null) 'weightKg': num.parse(_weight.text.trim()),
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.initial == null ? 'Request milk' : 'Correct request'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (_error != null) ErrorBanner(_error!),
            SegmentedButton<String>(
              segments: const [ButtonSegment(value: 'Outpatient', label: Text('Outpatient')), ButtonSegment(value: 'Inpatient', label: Text('Inpatient'))],
              selected: {_type},
              onSelectionChanged: (s) => setState(() => _type = s.first),
            ),
            TextField(controller: _qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Requested quantity (mL)')),
            if (_type == 'Inpatient') ...[
              TextField(controller: _facility, maxLength: 150, decoration: const InputDecoration(labelText: 'Hospital / facility')),
              TextField(controller: _ward, maxLength: 100, decoration: const InputDecoration(labelText: 'Ward')),
            ],
            TextField(controller: _weight, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Baby\'s current weight in kg (optional)')),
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
        ElevatedButton(onPressed: _submit, child: const Text('Submit')),
      ],
    );
  }
}

/// Staff list of requests.
class RequestsScreen extends StatefulWidget {
  const RequestsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<RequestsScreen> createState() => _RequestsScreenState();
}

class _RequestsScreenState extends State<RequestsScreen> {
  List<Map<String, dynamic>> _items = [];
  String? _status;
  num? _stock;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        widget.auth.api.get('/requests', query: {'limit': '100', 'status': _status}),
        widget.auth.api.get('/requests/stock'),
      ]);
      setState(() {
        _items = asMaps(results[0].data);
        _stock = (results[1].data as Map)['availableMl'] as num?;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Milk requests', style: Theme.of(context).textTheme.headlineMedium),
        if (_stock != null) Text('Released milk available: ${formatMl(_stock)}'),
        const SizedBox(height: 8),
        SizedBox(
          width: 280,
          child: DropdownButtonFormField<String?>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: [
              const DropdownMenuItem(value: null, child: Text('All')),
              ...requestStatusLabels.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))),
            ],
            onChanged: (v) {
              _status = v;
              _load();
            },
          ),
        ),
        const SizedBox(height: 8),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ErrorBanner(_error!),
        if (!_loading && _items.isEmpty) const EmptyState('No requests found.'),
        ..._items.map((r) => Card(
              child: ListTile(
                title: Text('${r['requestNumber']} · ${r['childName']}'),
                subtitle: Text('${r['requestType']}${r['ward'] != null ? ' · ${r['facility']} ${r['ward']}' : ''} · '
                    '${formatMl(r['requestedQuantityMl'])} · ${formatDate(parseDate(r['requestDate']))}'
                    '${r['willingToWait'] == true ? ' · willing to wait' : ''}'),
                trailing: StatusBadge(requestLabel(r['status'])),
                onTap: () => context.go('/app/requests/${r['_id']}'),
              ),
            )),
      ]),
    );
  }
}

/// One request. Shows the actions the user's role allows at the current status.
class RequestDetailScreen extends StatefulWidget {
  const RequestDetailScreen({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<RequestDetailScreen> createState() => _RequestDetailScreenState();
}

class _RequestDetailScreenState extends State<RequestDetailScreen> {
  Map<String, dynamic>? _r;
  Map<String, dynamic>? _validation;
  bool _busy = false;
  String? _error;

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await _api.get('/requests/${widget.id}');
      Map<String, dynamic>? val;
      if (widget.auth.user!.can(['requests.manage'])) {
        val = Map<String, dynamic>.from((await _api.get('/requests/${widget.id}/validation')).data as Map);
      }
      setState(() {
        _r = Map<String, dynamic>.from(r.data as Map);
        _validation = val;
        _error = null;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  Future<void> _post(String path, [Map<String, dynamic>? body]) async {
    setState(() => _busy = true);
    try {
      await _api.post('/requests/${widget.id}/$path', body: body);
      if (mounted) showSnack(context, 'Saved.');
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _withReason(String path, String title, {String? action}) async {
    final reason = await askReason(context, title: title);
    if (reason != null) await _post(path, {if (action != null) 'action': action, 'reason': reason});
  }

  Future<void> _approve() async {
    final r = _r!;
    final qty = TextEditingController(text: '${r['requestedQuantityMl']}');
    final note = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Approve request'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: qty, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Approved quantity (mL)')),
          TextField(controller: note, decoration: const InputDecoration(labelText: 'Notes (optional)')),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Approve')),
        ],
      ),
    );
    if (ok == true) {
      await _post('review', {
        'action': 'approve',
        'approvedQuantityMl': num.tryParse(qty.text.trim()) ?? 0,
        if (note.text.trim().isNotEmpty) 'reason': note.text.trim(),
      });
    }
    qty.dispose();
    note.dispose();
  }

  Future<void> _allocate() async {
    try {
      final s = Map<String, dynamic>.from((await _api.get('/requests/${widget.id}/allocation-suggestion')).data as Map);
      if (!mounted) return;
      final items = await showDialog<List<Map<String, dynamic>>>(context: context, builder: (_) => _AllocateDialog(suggestion: s));
      if (items != null) await _post('allocate', {'items': items});
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _dispense() async {
    List<Map<String, dynamic>> couriers = [];
    try {
      couriers = asMaps((await _api.get('/requests/couriers')).data);
    } catch (_) {
      // The courier list is optional.
    }
    if (!mounted) return;
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _DispenseDialog(couriers: couriers));
    if (body != null) await _post('dispense', body);
  }

  Future<void> _complete() async {
    final inpatient = _r!['requestType'] == 'Inpatient';
    final recv = TextEditingController(text: '${(_r!['dispensing'] as Map?)?['receivingPerson'] ?? ''}');
    final ack = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        title: const Text('Complete hand-over'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: recv, decoration: const InputDecoration(labelText: 'Received by (name)')),
          TextField(
            controller: ack,
            decoration: InputDecoration(labelText: inpatient ? 'Acknowledged by ward staff (required)' : 'Acknowledged by (optional)'),
          ),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Complete')),
        ],
      ),
    );
    if (ok == true) {
      await _post('complete', {
        if (recv.text.trim().isNotEmpty) 'receivingPerson': recv.text.trim(),
        if (ack.text.trim().isNotEmpty) 'acknowledgedBy': ack.text.trim(),
      });
    }
    recv.dispose();
    ack.dispose();
  }

  Future<void> _resubmit() async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => RequestFormDialog(initial: _r));
    if (body == null) return;
    try {
      await _api.patch('/requests/${widget.id}', body: body);
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  List<Widget> _actions(Map<String, dynamic> r) {
    final u = widget.auth.user!;
    final st = '${r['status']}';
    final owner = u.role == 'Recipient';
    final review = u.can(['requests.manage']);
    final inv = u.can(['inventory.manage']);
    final release = u.can(['inventory.manage', 'delivery.manage']);
    Widget btn(String label, VoidCallback onTap, {bool primary = true}) =>
        primary ? ElevatedButton(onPressed: _busy ? null : onTap, child: Text(label)) : OutlinedButton(onPressed: _busy ? null : onTap, child: Text(label));
    return [
      if (owner && st == 'ForCorrection') btn('Correct and resubmit', _resubmit),
      if (review && st == 'Submitted') btn('Start review', () => _post('review', {'action': 'startReview'})),
      if (review && (st == 'Submitted' || st == 'UnderReview')) ...[
        btn('Approve', _approve),
        btn('Ask for correction', () => _withReason('review', 'Reason for correction', action: 'correction'), primary: false),
        btn('Reject', () => _withReason('review', 'Reason for rejection', action: 'reject'), primary: false),
      ],
      if (review && st == 'WaitingForMilkAvailability') ...[
        btn('Check availability', () => _post('recheck')),
        btn('Reject', () => _withReason('review', 'Reason for rejection', action: 'reject'), primary: false),
      ],
      if (inv && st == 'Approved') btn('Allocate bottles', _allocate),
      if (inv && st == 'ForPreparation') btn('Mark prepared', () => _post('prepare')),
      if (inv && (st == 'ForPreparation' || st == 'ReadyForRelease')) btn('Release allocation', () => _withReason('deallocate', 'Why release the allocation?'), primary: false),
      if (release && st == 'ReadyForRelease') btn('Dispense', _dispense),
      if (release && st == 'ForPickupOrDelivery') btn('Complete hand-over', _complete),
      if ((owner && recipientCancellable.contains(st)) || (!owner && !closedRequestStatuses.contains(st) && st != 'ForPickupOrDelivery'))
        btn('Cancel request', () => _withReason('cancel', 'Cancel this request?'), primary: false),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final r = _r;
    if (r == null) return Center(child: _error != null ? ErrorBanner(_error!) : const CircularProgressIndicator());
    final u = widget.auth.user!;
    final patient = (r['patientSnapshot'] as Map?) ?? const {};
    final assess = (r['assessmentSnapshot'] as Map?) ?? const {};
    final disp = (r['dispensing'] as Map?) ?? const {};
    final docs = (r['documents'] as Map?) ?? const {};
    final val = _validation;
    final open = !closedRequestStatuses.contains(r['status']);
    final canAttach = open && (u.role == 'Recipient' || u.can(['requests.manage']));

    Widget row(String k, Object? v) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 170, child: Text(k, style: const TextStyle(fontWeight: FontWeight.w600))),
            Expanded(child: Text(v == null || '$v'.isEmpty ? '-' : '$v')),
          ]),
        );

    return SingleChildScrollView(
      child: ResponsiveCenter(
        maxWidth: 900,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              onPressed: () => context.go(u.role == 'Recipient' ? '/app/my-requests' : '/app/requests'),
            ),
            Expanded(child: Text('${r['requestNumber']}', style: Theme.of(context).textTheme.headlineMedium)),
            StatusBadge(requestLabel(r['status'])),
          ]),
          if (_busy) const LinearProgressIndicator(),
          if (val != null) ...[
            ...((val['blocking'] as List?) ?? const []).map((m) => ErrorBanner('$m')),
            ...((val['warnings'] as List?) ?? const []).map((m) => InfoBanner('$m', icon: Icons.warning_amber)),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: _actions(r)),
          const SizedBox(height: 12),
          row('Child', r['childName']),
          row('Parent / guardian', r['recipientName']),
          row('Type', '${r['requestType']}${r['ward'] != null ? ' · ${r['facility']} · ${r['ward']}' : ''}'),
          row('Requested', formatMl(r['requestedQuantityMl'])),
          row('Approved', r['approvedQuantityMl'] == null ? null : formatMl(r['approvedQuantityMl'])),
          row('Willing to wait', r['willingToWait'] == true ? 'Yes' : 'No'),
          row('Age at request', patient['ageDays'] == null ? null : '${patient['ageDays']} days'),
          row('Weight', patient['weightKg'] == null ? null : '${patient['weightKg']} kg'),
          row('Assessed quantity', assess['assessedQuantityMl'] == null ? null : formatMl(assess['assessedQuantityMl'])),
          row('Assessment period', assess['periodStart'] == null ? null : '${formatDate(parseDate(assess['periodStart']))} to ${formatDate(parseDate(assess['periodEnd']))}'),
          if ((r['approval'] as Map?)?['decisionReason'] != null) row('Reviewer note', (r['approval'] as Map)['decisionReason']),
          if (disp['method'] != null) ...[
            row('Dispensed', '${formatMl(disp['dispensedQuantityMl'])} · ${disp['method']} · ${formatDateTime(parseDate(disp['releaseDate']))}'),
            row('Received by', disp['receivingPerson']),
            if (disp['deliveryDetails'] is Map) ...[
              row('Delivery address', (disp['deliveryDetails'] as Map)['address']),
              row('Acknowledged by', (disp['deliveryDetails'] as Map)['acknowledgedBy']),
            ],
          ],
          const SizedBox(height: 12),
          Text('Documents', style: Theme.of(context).textTheme.titleLarge),
          for (final kind in const ['prescription', 'clinicalAbstract', 'others'])
            ListTile(
              dense: true,
              title: Text({'prescription': 'Prescription', 'clinicalAbstract': 'Clinical abstract', 'others': 'Other documents'}[kind]!),
              subtitle: Text(asMaps(docs[kind]).map((d) => d['originalFilename']).join(', ').ifEmpty('None')),
              trailing: canAttach
                  ? IconButton(tooltip: 'Attach', icon: const Icon(Icons.upload_file), onPressed: () => _upload(context, _api, widget.id, kind, _load))
                  : null,
            ),
          if (r['allocations'] is List && (r['allocations'] as List).isNotEmpty) ...[
            Text('Allocated bottles', style: Theme.of(context).textTheme.titleLarge),
            ...asMaps(r['allocations']).map((a) {
              final inv = (a['inventory'] as Map?) ?? const {};
              return ListTile(
                dense: true,
                title: Text('${inv['inventoryCode'] ?? ''} · ${formatMl(a['quantityMl'])}'),
                subtitle: Text('${inv['facility'] ?? ''} / ${inv['storageUnit'] ?? ''} · expires ${formatDate(parseDate(inv['expirationDate']))}'),
              );
            }),
          ],
          const SizedBox(height: 12),
          Text('History', style: Theme.of(context).textTheme.titleLarge),
          ...asMaps(r['statusHistory']).map((h) => ListTile(
                dense: true,
                title: Text('${h['from'] == null ? '' : '${requestLabel(h['from'])} → '}${requestLabel(h['to'])}'),
                subtitle: Text([formatDateTime(parseDate(h['at'])), if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' · ')),
              )),
        ]),
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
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
      final id = '${b['_id']}';
      _qty[id] = TextEditingController(text: plan[id]?.toString() ?? '');
    }
  }

  @override
  void dispose() {
    for (final c in _qty.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottles = asMaps(widget.suggestion['bottles']);
    final short = widget.suggestion['shortMl'] as num? ?? 0;
    return AlertDialog(
      title: const Text('Allocate bottles'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: Column(children: [
          const InfoBanner('Suggested: earliest expiry first. Adjust the amounts if needed.'),
          if (short > 0) ErrorBanner('Short by ${formatMl(short)}.'),
          Expanded(
            child: ListView(
              children: bottles
                  .map((b) => ListTile(
                        dense: true,
                        title: Text('${b['inventoryCode']} · ${formatMl(b['availableMl'])} available'),
                        subtitle: Text('${b['facility']} / ${b['storageUnit']} · expires ${formatDate(parseDate(b['expirationDate']))}'),
                        trailing: SizedBox(
                          width: 90,
                          child: TextField(
                            controller: _qty['${b['_id']}'],
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'mL'),
                          ),
                        ),
                      ))
                  .toList(),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: () {
            final items = <Map<String, dynamic>>[];
            _qty.forEach((id, c) {
              final q = num.tryParse(c.text.trim());
              if (q != null && q > 0) items.add({'inventoryId': id, 'quantityMl': q});
            });
            if (items.isNotEmpty) Navigator.pop(context, items);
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
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const InfoBanner('Dispensing deducts the allocated milk from the bottles.'),
          SegmentedButton<String>(
            segments: const [ButtonSegment(value: 'Pickup', label: Text('Pickup')), ButtonSegment(value: 'Delivery', label: Text('Delivery'))],
            selected: {_method},
            onSelectionChanged: (s) => setState(() => _method = s.first),
          ),
          if (_method == 'Pickup') TextField(controller: _person, decoration: const InputDecoration(labelText: 'Person picking up (optional now)')),
          if (_method == 'Delivery') ...[
            TextField(controller: _address, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Delivery address or ward')),
            DropdownButtonFormField<String>(
              initialValue: _courier,
              decoration: const InputDecoration(labelText: 'Courier (optional)'),
              items: widget.couriers.map((c) => DropdownMenuItem(value: '${c['_id']}', child: Text('${c['fullName']}'))).toList(),
              onChanged: (v) => setState(() => _courier = v),
            ),
          ],
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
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
