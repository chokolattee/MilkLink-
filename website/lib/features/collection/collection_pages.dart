import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';
import '../operations/storage_pages.dart' show receiveCollection;

const _scheduleStatuses = scheduleStatusFlow;

/// Active outpost names for dropdowns. Falls back to an empty list on error,
/// so the form shows a free-text field instead.
Future<List<String>> _outpostNames(ApiClient api) async {
  try {
    final r = await api.get('/outposts');
    return [for (final o in asMaps(r.data)) '${o['name']}'];
  } catch (_) {
    return const [];
  }
}

/// Outpost field: a dropdown of managed outposts, or free text when none exist.
class _OutpostField extends StatefulWidget {
  const _OutpostField({required this.api, required this.controller});
  final ApiClient api;
  final TextEditingController controller;

  @override
  State<_OutpostField> createState() => _OutpostFieldState();
}

class _OutpostFieldState extends State<_OutpostField> {
  List<String>? _names;

  @override
  void initState() {
    super.initState();
    _outpostNames(widget.api).then((n) {
      if (mounted) setState(() => _names = n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final names = _names;
    if (names == null || names.isEmpty) {
      return TextFormField(controller: widget.controller, maxLength: 100, decoration: const InputDecoration(labelText: 'Outpost (optional)'));
    }
    final current = widget.controller.text.trim();
    return DropdownButtonFormField<String?>(
      initialValue: names.contains(current) ? current : null,
      isExpanded: true,
      decoration: const InputDecoration(labelText: 'Outpost (optional)'),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('—')),
        for (final n in names) DropdownMenuItem<String?>(value: n, child: Text(n)),
      ],
      onChanged: (v) => widget.controller.text = v ?? '',
    );
  }
}

/// Read-only outpost of a linked schedule, from its Outpost record.
class _LinkedOutpost extends StatelessWidget {
  const _LinkedOutpost(this.o);
  final Map<String, dynamic> o;

  @override
  Widget build(BuildContext context) {
    final days = ((o['operatingDays'] as List?) ?? const []).join(', ');
    final details = [
      [o['address'], o['barangay'] == null ? null : 'Brgy. ${o['barangay']}'].where((x) => x != null && '$x'.isNotEmpty).join(', '),
      [days, o['operatingHours']].where((x) => x != null && '$x'.isNotEmpty).join(' '),
      o['contactNumber'],
    ].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
    return InputDecorator(
      decoration: const InputDecoration(labelText: 'Outpost (from the collection request)', prefixIcon: Icon(Icons.storefront_outlined)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('${o['name']}${o['active'] == false ? ' (inactive)' : ''}', style: Theme.of(context).textTheme.titleSmall),
        if (details.isNotEmpty) Text(details, style: Theme.of(context).textTheme.bodySmall),
      ]),
    );
  }
}

// ============================================================ schedules

/// Collection schedules: table with status and assignment filters, row actions
/// for each step of a pickup, and a dialog to create a schedule.
class SchedulesPage extends StatefulWidget {
  const SchedulesPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SchedulesPage> createState() => _SchedulesPageState();
}

class _SchedulesPageState extends State<SchedulesPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/schedules', sortKey: 'pickupAt', ascending: true)..load();
  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    try {
      await action();
      if (mounted) showSnack(context, done);
      await _q.load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _create() async {
    final input = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ScheduleDialog(api: _api));
    if (input != null) await _run(() => _api.post('/schedules', body: input), 'Pickup scheduled.');
  }

  Future<void> _assign(RecordRow s) async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _AssignPersonnelDialog(api: _api, schedule: s));
    if (body == null) return;
    final manual = body.containsKey('manual');
    await _run(() => _api.post('/schedules/${s['_id']}/assign', body: body),
        manual ? 'Personnel assigned. They have no account, so contact them directly.' : 'Personnel assigned and notified.');
  }

  Future<void> _showPersonnel(RecordRow s) async {
    final p = PickupPersonnel.of(s);
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Pickup personnel · ${s['scheduleCode']}'),
        content: SizedBox(
          width: 420,
          child: p == null
              ? const Text('Nobody is assigned yet.')
              : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  _PersonnelTag(p),
                  const SizedBox(height: 12),
                  FieldList([
                    ('Name', p.name),
                    if (p.username != null) ('Username', p.username),
                    ('Contact number', p.contactNumber ?? 'Not given'),
                    ('Notifications', p.hasAccount ? 'Sent in MilkLink' : 'None. Coordinate by phone.'),
                  ]),
                ]),
        ),
        actions: [
          if (openScheduleStatuses.contains(s['status']) && s['status'] != 'Requested')
            TextButton(
                onPressed: () {
                  Navigator.pop(ctx);
                  _assign(s);
                },
                child: const Text('Change')),
          FilledButton(onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Future<void> _reschedule(RecordRow s) async {
    final at = await pickDateTime(context, initial: parseDate(s['pickupAt']));
    if (at == null || !mounted) return;
    final reason = await showDecisionDialog(context,
        title: 'Reschedule pickup', message: 'New time: ${formatDateTime(at)}.', confirm: 'Reschedule', requireReason: true);
    if (reason == null) return;
    await _run(() => _api.post('/schedules/${s['_id']}/reschedule', body: {'pickupAt': at.toUtc().toIso8601String(), 'reason': reason}),
        'Pickup rescheduled.');
  }

  Future<void> _close(RecordRow s, String action, String title) async {
    final reason = await showDecisionDialog(context,
        title: title, message: '${s['scheduleCode']} · ${s['donorName']}', confirm: title, requireReason: true, destructive: true);
    if (reason == null) return;
    await _run(() => _api.post('/schedules/${s['_id']}/$action', body: {'reason': reason}), 'Schedule updated.');
  }

  @override
  Widget build(BuildContext context) {
    bool open(RecordRow r) => openScheduleStatuses.contains(r['status']);
    return PortalPage(
      title: 'Collection Schedules',
      subtitle: 'Drop-off and hospital pickup requests from donors, and schedules made by staff.',
      actions: [
        OutlinedButton.icon(onPressed: () => milkLinkGo(context, '/app/collections/new'), icon: const Icon(Icons.add_task), label: const Text('Record collection')),
        FilledButton.icon(onPressed: _create, icon: const Icon(Icons.add), label: const Text('New schedule')),
      ],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Schedule code or donor',
          filters: const [
            FilterOption('status', 'Status', _scheduleStatuses),
            FilterOption('collectionMethod', 'Method', ['Pickup', 'DropOff'], labels: collectionMethodLabels),
          ],
          actions: [
            // Rebuilds with the query, so "Clear filters" also clears the chip.
            ListenableBuilder(
              listenable: _q,
              builder: (_, __) => FilterChip(
                label: const Text('Assigned to me'),
                selected: _q.filters['assignedToMe'] == 'true',
                onSelected: (v) => _q.setFilter('assignedToMe', v ? 'true' : null),
              ),
            ),
          ],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No schedules found.',
          columns: [
            TableCol.field('Code', 'scheduleCode', sortKey: 'scheduleCode'),
            TableCol('Method', (r) => Text(collectionMethodOf(r) == 'DropOff' ? 'Drop-off' : 'Pickup'),
                text: (r) => collectionMethodLabels[collectionMethodOf(r)]!),
            TableCol('Date and time', (r) => Text(when(r['pickupAt'])), sortKey: 'pickupAt', text: (r) => when(r['pickupAt'])),
            TableCol.field('Donor', 'donorName', sortKey: 'donorName'),
            TableCol('Address', (r) => Text('${r['pickupAddress'] ?? ''}', overflow: TextOverflow.ellipsis, maxLines: 2), flex: 2,
                text: (r) => '${r['pickupAddress'] ?? ''}'),
            TableCol.field('Contact', 'contactNumber'),
            TableCol.field('Outpost', 'outpost', sortKey: 'outpost'),
            TableCol('Assigned', (r) {
              final p = PickupPersonnel.of(r);
              return p == null ? const Text('—') : _PersonnelTag(p, compact: true);
            }, text: (r) => PickupPersonnel.of(r)?.detail ?? ''),
            TableCol.status('Status', 'status', sortKey: 'status'),
          ],
          rowActions: [
            RowAction('Confirm schedule', Icons.check, (r) => _run(() => _api.post('/schedules/${r['_id']}/confirm'), 'Request confirmed. The donor was notified.'),
                visible: (r) => r['status'] == 'Requested'),
            RowAction('Reject request', Icons.block, (r) => _close(r, 'reject', 'Reject request'),
                visible: (r) => r['status'] == 'Requested', destructive: true),
            RowAction('Assign personnel', Icons.person_add_alt, _assign,
                visible: (r) => open(r) && r['status'] != 'Requested' && PickupPersonnel.of(r) == null),
            RowAction('Change personnel', Icons.manage_accounts_outlined, _assign,
                visible: (r) => open(r) && r['status'] != 'Requested' && PickupPersonnel.of(r) != null),
            RowAction('Personnel details', Icons.badge_outlined, _showPersonnel, visible: (r) => PickupPersonnel.of(r) != null),
            RowAction('Mark completed', Icons.task_alt, (r) => _run(() => _api.post('/schedules/${r['_id']}/complete'), 'Collection completed. The donor was notified.'),
                visible: (r) => r['status'] == 'Collected'),
            RowAction(
                'Record collection',
                Icons.add_task,
                (r) => milkLinkGo(context, Uri(path: '/app/collections/new', queryParameters: {'scheduleId': '${r['_id']}', 'donorId': '${r['donor']}'}).toString()),
                visible: open),
            RowAction('Reschedule', Icons.event_repeat, _reschedule, visible: open),
            RowAction('Mark missed', Icons.event_busy, (r) => _close(r, 'missed', 'Mark missed'), visible: open, destructive: true),
            RowAction('Cancel pickup', Icons.cancel_outlined, (r) => _close(r, 'cancel', 'Cancel pickup'), visible: open, destructive: true),
          ],
        ),
      ],
    );
  }
}

/// Shows who is assigned and whether they have a MilkLink account.
class _PersonnelTag extends StatelessWidget {
  const _PersonnelTag(this.p, {this.compact = false});
  final PickupPersonnel p;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final icon = Icon(p.hasAccount ? Icons.verified_user_outlined : Icons.person_outline,
        size: 16, color: p.hasAccount ? scheme.primary : scheme.onSurfaceVariant);
    final tag = Text(p.hasAccount ? 'Account' : 'No account',
        style: Theme.of(context).textTheme.labelSmall?.copyWith(color: p.hasAccount ? scheme.primary : scheme.onSurfaceVariant));
    if (compact) {
      return Tooltip(
        message: p.hasAccount ? 'MilkLink account · notified in the app' : 'No MilkLink account${p.contactNumber == null ? '' : ' · ${p.contactNumber}'}',
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          icon,
          const SizedBox(width: 4),
          Flexible(child: Text(p.name, overflow: TextOverflow.ellipsis)),
        ]),
      );
    }
    return Row(children: [icon, const SizedBox(width: 6), tag]);
  }
}

/// Assigns pickup personnel: search an existing staff account, or enter a
/// collector who has no MilkLink account. Pops the request body for
/// POST /schedules/:id/assign, or null when cancelled.
class _AssignPersonnelDialog extends StatefulWidget {
  const _AssignPersonnelDialog({required this.api, required this.schedule});
  final ApiClient api;
  final RecordRow schedule;

  @override
  State<_AssignPersonnelDialog> createState() => _AssignPersonnelDialogState();
}

class _AssignPersonnelDialogState extends State<_AssignPersonnelDialog> {
  late final PickupPersonnel? _current = PickupPersonnel.of(widget.schedule);
  late bool _manual = _current?.hasAccount == false;
  final _form = GlobalKey<FormState>();
  final _q = TextEditingController();
  late final _name = TextEditingController(text: _manual ? _current?.name : '');
  late final _contact = TextEditingController(text: _manual ? _current?.contactNumber : '');
  Timer? _debounce;
  List<Map<String, dynamic>> _results = [];
  Map<String, dynamic>? _picked;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _search();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    for (final c in [_q, _name, _contact]) {
      c.dispose();
    }
    super.dispose();
  }

  void _onQuery(String _) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 300), _search);
  }

  Future<void> _search() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = _q.text.trim();
      final r = await widget.api.get('/schedules/personnel', query: {if (q.isNotEmpty) 'q': q});
      if (mounted) setState(() => _results = asMaps(r.data));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool get _canSave => _manual ? _name.text.trim().length >= 2 : _picked != null;

  void _save() {
    if (_manual) {
      if (!_form.currentState!.validate()) return;
      Navigator.pop(context, assignManualBody(_name.text, _contact.text));
    } else {
      Navigator.pop(context, assignAccountBody('${_picked!['_id']}'));
    }
  }

  Widget _accountPanel(BuildContext context) {
    final currentId = '${mapOf(widget.schedule['assignedPersonnel'])['_id']}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        controller: _q,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Search staff by name, username, email or contact',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: _onQuery,
        onSubmitted: (_) => _search(),
      ),
      SizedBox(height: 4, child: _loading ? const LinearProgressIndicator() : null),
      if (_error != null) ErrorBanner(_error!),
      // A Column, not a ListView: AlertDialog measures intrinsic width, which
      // viewports cannot report. The dialog's own scroll view handles long lists.
      _results.isEmpty && !_loading
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('No active staff with collection permission match. Enter the personnel manually instead.'),
              )
            : Column(mainAxisSize: MainAxisSize.min, children: [
                for (final p in _results)
                  ListTile(
                    dense: true,
                    selected: _picked?['_id'] == p['_id'],
                    leading: Icon(_picked?['_id'] == p['_id'] ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                    title: Text('${p['fullName']}${'${p['_id']}' == currentId ? ' (current)' : ''}'),
                    subtitle: Text([
                      if (p['username'] != null) '@${p['username']}',
                      '${p['role']}',
                      if (p['contactNumber'] != null) '${p['contactNumber']}',
                    ].join(' · ')),
                    onTap: () => setState(() => _picked = p),
                  ),
              ]),
      const SizedBox(height: 8),
      const InfoBanner('The selected staff member is notified in MilkLink.'),
    ]);
  }

  Widget _manualPanel() {
    return Form(
      key: _form,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const InfoBanner('Use this for hospital collection personnel without a MilkLink account. '
            'No account is created and no app notification is sent. Contact them directly.'),
        const SizedBox(height: 8),
        TextFormField(
          controller: _name,
          autofocus: true,
          maxLength: 150,
          decoration: const InputDecoration(labelText: 'Full name *'),
          validator: manualPersonnelNameError,
          onChanged: (_) => setState(() {}),
        ),
        TextFormField(
          controller: _contact,
          maxLength: 20,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(labelText: 'Contact number (optional)'),
          validator: manualPersonnelContactError,
        ),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final current = _current;
    return AlertDialog(
      title: Text('${current == null ? 'Assign' : 'Change'} pickup personnel · ${widget.schedule['scheduleCode']}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (current != null) ...[
              Text('Currently assigned: ${current.detail}', style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 12),
            ],
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('Select existing account'), icon: Icon(Icons.manage_search)),
                ButtonSegment(value: true, label: Text('Enter personnel without an account'), icon: Icon(Icons.edit_note)),
              ],
              selected: {_manual},
              onSelectionChanged: (v) => setState(() => _manual = v.first),
            ),
            const SizedBox(height: 16),
            if (_manual) _manualPanel() else _accountPanel(context),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _canSave ? _save : null, child: Text(current == null ? 'Assign' : 'Save assignment')),
      ],
    );
  }
}

class _ScheduleDialog extends StatefulWidget {
  const _ScheduleDialog({required this.api});
  final ApiClient api;

  @override
  State<_ScheduleDialog> createState() => _ScheduleDialogState();
}

class _ScheduleDialogState extends State<_ScheduleDialog> {
  Map<String, dynamic>? _donor;
  DateTime? _when;
  final _address = TextEditingController();
  final _outpost = TextEditingController();
  final _contact = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    for (final c in [_address, _outpost, _contact, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  String? _opt(TextEditingController c) => c.text.trim().isEmpty ? null : c.text.trim();

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('New pickup schedule'),
      content: SizedBox(
        width: 640,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DonorPicker(
              api: widget.api,
              selected: _donor,
              onSelected: (d) => setState(() {
                _donor = d;
                if (d != null && _address.text.isEmpty) _address.text = '${d['address'] ?? ''}';
              }),
            ),
            const SizedBox(height: 8),
            FormGrid(maxColumns: 2, children: [
              FormSpan(OutlinedButton.icon(
                onPressed: () async {
                  final w = await pickDateTime(context, initial: _when);
                  if (w != null) setState(() => _when = w);
                },
                icon: const Icon(Icons.event),
                label: Text(_when == null ? 'Choose date and time' : formatDateTime(_when)),
              )),
              FormSpan(_OutpostField(api: widget.api, controller: _outpost)),
              FormSpan(TextField(controller: _address, maxLength: 300, decoration: const InputDecoration(labelText: 'Pickup address')), span: 2),
              FormSpan(TextField(controller: _contact, maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person (optional)'))),
              FormSpan(TextField(controller: _notes, maxLength: 2000, decoration: const InputDecoration(labelText: 'Notes (optional)'))),
            ]),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _donor == null || _when == null
              ? null
              : () => Navigator.pop(context, {
                    'donorId': _donor!['_id'],
                    'pickupAt': _when!.toUtc().toIso8601String(),
                    if (_opt(_address) != null) 'pickupAddress': _opt(_address),
                    if (_opt(_outpost) != null) 'outpost': _opt(_outpost),
                    if (_opt(_contact) != null) 'contactPerson': _opt(_contact),
                    if (_opt(_notes) != null) 'notes': _opt(_notes),
                  }),
          child: const Text('Create'),
        ),
      ],
    );
  }
}

// ============================================================ collection form

/// Records a collection with individually measured bags. A retried submit
/// reuses the same Idempotency-Key, so it never creates a second donation.
/// On a network failure the collection can be queued on this device.
class CollectionFormPage extends StatefulWidget {
  const CollectionFormPage({super.key, required this.auth, this.scheduleId, this.donorId});
  final AuthController auth;
  final String? scheduleId;
  final String? donorId;

  @override
  State<CollectionFormPage> createState() => _CollectionFormPageState();
}

class _CollectionFormPageState extends State<CollectionFormPage> {
  final _form = GlobalKey<FormState>();
  final _idempotencyKey = uuidV4();
  Map<String, dynamic>? _donor;
  DateTime _collectedAt = DateTime.now();
  String _blood = 'Pending';
  final _outpost = TextEditingController();
  final _location = TextEditingController();
  final _notes = TextEditingController();
  final List<BagEntry> _bags = [BagEntry()];
  bool _saving = false;
  String? _error;

  // Linked schedule and the donor's declaration (estimates only, never saved as collected).
  Map<String, dynamic>? _schedule;
  List<Map<String, dynamic>> _declared = const [];
  bool _loadingSchedule = false;
  bool _measured = false;

  @override
  void initState() {
    super.initState();
    if (widget.donorId != null) _loadDonor(widget.donorId!);
    if (widget.scheduleId != null) _loadSchedule(widget.scheduleId!);
  }

  /// Prefills bags, outpost and location from the linked schedule. Each bag starts
  /// with the donor's estimate; staff replace it with the measured volume.
  Future<void> _loadSchedule(String id) async {
    setState(() => _loadingSchedule = true);
    try {
      final s = mapOf((await widget.auth.api.get('/schedules/$id')).data);
      if (!mounted) return;
      final declared = asMaps(s['estimatedBags']);
      setState(() {
        _schedule = s;
        _declared = declared;
        if (_location.text.isEmpty && s['pickupAddress'] != null) _location.text = '${s['pickupAddress']}'.characters.take(200).toString();
        if (declared.isNotEmpty) {
          for (final b in _bags) {
            b.dispose();
          }
          _bags
            ..clear()
            ..addAll(declared.map((d) => BagEntry()
              ..volume.text = '${d['volumeMl'] ?? ''}'
              ..label.text = '${d['label'] ?? ''}'));
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = 'Could not load the linked schedule: ${errorText(e)}');
    } finally {
      if (mounted) setState(() => _loadingSchedule = false);
    }
  }

  num get _declaredTotal => _declared.fold<num>(0, (s, d) => s + (num.tryParse('${d['volumeMl']}') ?? 0));

  Future<void> _loadDonor(String id) async {
    try {
      final list = asMaps((await widget.auth.api.get('/schedules/donors', query: {'id': id})).data);
      if (!mounted) return;
      setState(() {
        if (list.isNotEmpty) {
          _donor = list.first;
        } else {
          _error = 'This donor is not currently verified and eligible.';
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    }
  }

  @override
  void dispose() {
    for (final c in [_outpost, _location, _notes]) {
      c.dispose();
    }
    for (final b in _bags) {
      b.dispose();
    }
    super.dispose();
  }

  num get _total => _bags.fold<num>(0, (s, b) => s + (num.tryParse(b.volume.text.trim()) ?? 0));

  Future<void> _submit() async {
    if (_donor == null) {
      setState(() => _error = 'Choose the donor.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    if (_declared.isNotEmpty && !_measured) {
      setState(() => _error = 'Confirm that each bag was measured on receipt. The prefilled volumes are the donor\'s estimates.');
      return;
    }
    final differs = _declared.isNotEmpty && (_declared.length != _bags.length || _declaredTotal != _total);
    final ok = await confirmDialog(context,
        title: 'Save collection?',
        message: '${_bags.length} bag(s), total ${formatMl(_total)} measured, for ${_donor!['fullName']}. '
            '${differs ? 'This differs from the donor\'s declaration (${_declared.length} bag(s), ${formatMl(_declaredTotal)}). ' : ''}'
            'The measured bags become the official collection. Bag codes are generated on save.',
        confirm: 'Save');
    if (!ok) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    String two(int n) => n.toString().padLeft(2, '0');
    final body = <String, dynamic>{
      'donorId': _donor!['_id'],
      if (widget.scheduleId != null) 'scheduleId': widget.scheduleId,
      'collectionDate': _collectedAt.toUtc().toIso8601String(),
      'collectionTime': '${two(_collectedAt.hour)}:${two(_collectedAt.minute)}',
      // No outpost is sent: the server takes it from the linked schedule, if any.
      if (_location.text.trim().isNotEmpty) 'location': _location.text.trim(),
      'bloodSampleStatus': _blood,
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      'bags': _bags.map((b) => b.toJson()).toList(),
    };
    try {
      final r = await widget.auth.api.post('/donations', headers: {'Idempotency-Key': _idempotencyKey}, body: body);
      if (!mounted) return;
      final data = mapOf(r.data);
      showSnack(context, 'Donation ${data['donationCode']} recorded.');
      milkLinkGo(context, '/app/donations/${data['_id']}');
    } on ApiException catch (e) {
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null && mounted) {
        final save = await confirmDialog(context,
            title: 'No connection',
            message: 'The collection was not sent. Save it on this device and send it automatically when the connection returns? '
                'Bag codes are generated when it syncs.',
            confirm: 'Save offline');
        if (save) {
          await queue.enqueue(
              id: _idempotencyKey,
              label: 'Collection for ${_donor!['fullName']}: ${_bags.length} bag(s), ${formatMl(_total)}',
              path: '/donations',
              body: body);
          if (!mounted) return;
          showSnack(context, 'Saved on this device. It will sync automatically.');
          // The Offline Sync page is mobile-only; the top-bar sync indicator shows the queue here.
          milkLinkGo(context, Modules.donations.path);
          return;
        }
      }
      if (mounted) setState(() => _error = errorText(e));
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Form(
      key: _form,
      child: PortalPage(
        title: 'Record Collection',
        subtitle: widget.scheduleId != null ? 'Saving marks the linked pickup schedule as Collected.' : 'Measure and enter each bag separately.',
        actions: [
          OutlinedButton(onPressed: () => milkLinkGo(context, Modules.donations.path), child: const Text('Cancel')),
          FilledButton.icon(
            onPressed: _saving ? null : _submit,
            icon: _saving ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.save),
            label: const Text('Save collection'),
          ),
        ],
        children: [
          if (_error != null) ...[ErrorBanner(_error!), gap],
          if (_loadingSchedule) ...[const LinearProgressIndicator(), gap],
          if (_schedule != null) ...[
            InfoBanner('Linked to ${_schedule!['scheduleCode']} '
                '(${collectionMethodOf(_schedule!) == 'DropOff' ? 'drop-off' : 'pickup'}, ${when(_schedule!['pickupAt'])}). '
                '${_declared.isEmpty ? 'The donor did not declare bags; enter each bag received.' : 'The donor declared ${_declared.length} bag(s), ${formatMl(_declaredTotal)} in total. The bags below start with those estimates: replace each with the measured volume.'}'),
            gap,
          ],
          Panel(
            title: 'Donor and collection',
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.donorId == null)
                DonorPicker(api: widget.auth.api, selected: _donor, onSelected: (d) => setState(() => _donor = d))
              else if (_donor != null)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.person),
                  title: Text('${_donor!['fullName']}'),
                  subtitle: Text('${_donor!['donorCode']}'),
                ),
              const SizedBox(height: 12),
              FormGrid(children: [
                FormSpan(OutlinedButton.icon(
                  onPressed: () async {
                    final w = await pickDateTime(context, initial: _collectedAt, future: false);
                    if (w != null) setState(() => _collectedAt = w.isAfter(DateTime.now()) ? DateTime.now() : w);
                  },
                  icon: const Icon(Icons.schedule),
                  label: Text('Collected: ${formatDateTime(_collectedAt)}'),
                )),
                // Shown only for the linked schedule's own Outpost record, read-only. Hidden for
                // unscheduled collections and schedules without an outpost (e.g. hospital pickup).
                if (_schedule?['outpostDetails'] is Map)
                  FormSpan(_LinkedOutpost(mapOf(_schedule!['outpostDetails']))),
                FormSpan(DropdownButtonFormField<String>(
                  initialValue: _blood,
                  decoration: const InputDecoration(labelText: 'Blood sample status'),
                  items: bloodSampleStatuses.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
                  onChanged: (v) => setState(() => _blood = v ?? 'Pending'),
                )),
                FormSpan(TextFormField(controller: _location, maxLength: 200, decoration: const InputDecoration(labelText: 'Collection location (optional)')),
                    span: 3),
              ]),
            ]),
          ),
          gap,
          Panel(
            title: 'Milk bags (${_bags.length}) · total ${formatMl(_total)}',
            trailing: TextButton.icon(
              onPressed: _bags.length >= 100 ? null : () => setState(() => _bags.add(BagEntry())),
              icon: const Icon(Icons.add),
              label: const Text('Add bag'),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_declared.isNotEmpty && _declared.length != _bags.length)
                InfoBanner('Received ${_bags.length} bag(s); the donor declared ${_declared.length}. The received bags are saved as the official count.',
                    icon: Icons.warning_amber_outlined),
              for (var i = 0; i < _bags.length; i++) _bagRow(i, _bags[i]),
              if (_declared.isNotEmpty)
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _measured,
                  onChanged: (v) => setState(() => _measured = v ?? false),
                  title: const Text('I measured each bag on receipt and entered the actual volumes'),
                  subtitle: Text('Declared: ${_declared.length} bag(s), ${formatMl(_declaredTotal)} · Received: ${_bags.length} bag(s), ${formatMl(_total)}'),
                ),
            ]),
          ),
          gap,
          Panel(
            title: 'Notes',
            child: TextFormField(controller: _notes, maxLength: 2000, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ),
        ],
      ),
    );
  }

  Widget _bagRow(int i, BagEntry bag) {
    final declared = i < _declared.length ? _declared[i] : null;
    final volume = TextFormField(
            controller: bag.volume,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Measured volume (mL)',
              helperText: declared == null ? (_declared.isEmpty ? null : 'Not declared') : 'Declared ${formatMl(declared['volumeMl'] ?? 0)}',
            ),
            validator: bagVolumeError,
            onChanged: (_) => setState(() {}),
          );
    // Read-only: taken from the donor's registered children, never picked by staff.
    final child = InputDecorator(
            decoration: const InputDecoration(labelText: 'Child', enabled: false),
            child: Text(collectionChildName(_donor, schedule: _schedule), overflow: TextOverflow.ellipsis),
          );
    final label = TextFormField(controller: bag.label, maxLength: 200, decoration: const InputDecoration(labelText: 'Label (optional)', counterText: ''));
    final remove = _bags.length > 1
        ? IconButton(tooltip: 'Remove bag', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bags.removeAt(i).dispose()))
        : null;
    return Padding(
      key: ObjectKey(bag),
      padding: const EdgeInsets.only(bottom: 8),
      child: LayoutBuilder(builder: (context, c) {
        // The fixed-width row needs ~640 px; narrower windows stack the fields.
        if (c.maxWidth < 640) {
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [Expanded(child: Text('Bag ${i + 1}', style: Theme.of(context).textTheme.titleSmall)), if (remove != null) remove]),
            volume,
            const SizedBox(height: 8),
            child,
            const SizedBox(height: 8),
            label,
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 64, child: Padding(padding: const EdgeInsets.only(top: 16), child: Text('Bag ${i + 1}'))),
        SizedBox(width: 160, child: volume),
        const SizedBox(width: 12),
        SizedBox(width: 200, child: child),
        const SizedBox(width: 12),
        Expanded(child: label),
        if (remove != null) remove,
      ]);
      }),
    );
  }
}

// ============================================================ donations

/// Donation records with search by donation or bag code, status filters and sorting.
class DonationsPage extends StatefulWidget {
  const DonationsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<DonationsPage> createState() => _DonationsPageState();
}

class _DonationsPageState extends State<DonationsPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/donations', sortKey: 'collectionDate')..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  String _donor(RecordRow r) {
    final d = mapOf(r['donor']);
    return '${d['firstName'] ?? ''} ${d['lastName'] ?? ''}'.trim();
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Donations',
      subtitle: 'Collected milk, bag by bag. Open a donation to receive it into storage or record screening.',
      actions: [
        if (widget.auth.user!.can(['collection.manage']))
          FilledButton.icon(onPressed: () => milkLinkGo(context, '/app/collections/new'), icon: const Icon(Icons.add), label: const Text('Record collection')),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: 'Donation or bag code', filters: const [
          FilterOption('collectionStatus', 'Collection', ['Recorded', 'Received', 'Cancelled']),
          FilterOption('screeningStatus', 'Screening', ['Pending', 'Cleared', 'Failed']),
        ]),
        PortalTable(
          query: _q,
          emptyMessage: 'No donations found.',
          onRowTap: (r) => milkLinkGo(context, '/app/donations/${r['_id']}'),
          columns: [
            TableCol.field('Donation', 'donationCode', sortKey: 'donationCode'),
            TableCol('Donor', (r) => Text(_donor(r), overflow: TextOverflow.ellipsis), flex: 2, text: _donor),
            TableCol('Collected', (r) => Text(day(r['collectionDate'])), sortKey: 'collectionDate', text: (r) => day(r['collectionDate'])),
            TableCol.field('Outpost', 'collectionOutpost', sortKey: 'outpost'),
            TableCol.field('Bags', 'bagCount', sortKey: 'bagCount', numeric: true),
            TableCol('Volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
            TableCol.status('Collection', 'collectionStatus', sortKey: 'collectionStatus'),
            TableCol.status('Screening', 'screeningStatus', sortKey: 'screeningStatus'),
          ],
          rowActions: [RowAction('Open donation', Icons.open_in_new, (r) => milkLinkGo(context, '/app/donations/${r['_id']}'))],
        ),
      ],
    );
  }
}

/// One donation: details, bags and history, with receive, screening and waiver actions.
class DonationWorkspace extends StatefulWidget {
  const DonationWorkspace({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<DonationWorkspace> createState() => _DonationWorkspaceState();
}

class _DonationWorkspaceState extends State<DonationWorkspace> {
  bool _busy = false;
  ApiClient get _api => widget.auth.api;

  Future<void> _run(Future<void> Function() reload, Future<void> Function() action, String done) async {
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

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get('/donations/${widget.id}')).data),
      builder: (context, d, reload) {
        final user = widget.auth.user!;
        final donor = mapOf(d['donor']);
        final details = mapOf(d['collectionDetails']);
        final bags = asMaps(d['bags']);
        final inventory = {for (final i in asMaps(d['bagInventory'])) '${i['bagCode']}': i};
        return DetailWorkspace(
          title: '${d['donationCode']}',
          subtitle: '${donor['firstName'] ?? ''} ${donor['lastName'] ?? ''} · ${donor['donorCode'] ?? ''}',
          status: '${d['collectionStatus']}',
          onBack: () => milkLinkGo(context, Modules.donations.path),
          actions: [
            if (d['collectionStatus'] == 'Recorded' && user.can(['storage.manage']))
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        if (await receiveCollection(context, _api, {...d, '_id': widget.id})) await reload();
                      },
                icon: const Icon(Icons.kitchen),
                label: const Text('Receive into storage'),
              ),
            if (d['screeningStatus'] == 'Pending' && user.can(['laboratory.manage', 'donors.manage']))
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _ScreeningDialog());
                        if (body == null) return;
                        setState(() => _busy = true);
                        try {
                          final auto = mapOf(mapOf((await _api.patch('/donations/${widget.id}/screening', body: body)).data)['autoBatch']);
                          final made = asMaps(auto['batches']);
                          if (mounted) {
                            ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                              content: Text(made.isEmpty
                                  ? 'Screening status saved.'
                                  : 'Screening cleared. Draft batch ${made.map((b) => b['batchNumber']).join(', ')} created.'),
                              action: made.isEmpty
                                  ? null
                                  : SnackBarAction(
                                      label: 'Open batch',
                                      onPressed: () => milkLinkGo(this.context, '${Modules.batches.path}/${made.first['_id'] ?? made.first['id']}'),
                                    ),
                            ));
                          }
                          await reload();
                        } catch (e) {
                          if (mounted) showSnack(this.context, errorText(e));
                        } finally {
                          if (mounted) setState(() => _busy = false);
                        }
                      },
                icon: const Icon(Icons.verified_outlined),
                label: const Text('Record screening'),
              ),
            if (details['signedWaiver'] == null && user.can(['collection.manage']))
              OutlinedButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final file = await pickDocument(context);
                        if (file == null) return;
                        await _run(reload, () => _api.multipart('/donations/${widget.id}/waiver', fields: const {}, files: [file]),
                            'Signed waiver attached.');
                      },
                icon: const Icon(Icons.upload_file),
                label: const Text('Attach signed waiver'),
              ),
          ],
          main: [
            if (_busy) const LinearProgressIndicator(),
            Panel(
              title: 'Collection',
              child: FieldList([
                ('Collected', '${day(d['collectionDate'])} ${d['collectionTime'] ?? ''}'.trim()),
                ('Outpost', d['collectionOutpost']?.toString()),
                ('Location', details['location']?.toString()),
                ('Blood sample', bloodSampleStatuses[details['bloodSampleStatus']] ?? details['bloodSampleStatus']?.toString()),
                ('Recorded by', mapOf(details['recordedBy'])['fullName']?.toString()),
                ('Signed waiver', details['signedWaiver'] != null ? 'Attached' : 'Not attached'),
                ('Screening', statusLabel('${d['screeningStatus']}')),
                ('Notes', details['notes']?.toString()),
              ]),
            ),
            Panel(
              title: 'Bags (${d['bagCount']}) · ${ml(d['totalVolumeMl'])}',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Bag code')),
                    DataColumn(label: Text('Volume'), numeric: true),
                    DataColumn(label: Text('Collected')),
                    DataColumn(label: Text('Child')),
                    DataColumn(label: Text('Label')),
                    DataColumn(label: Text('Storage status')),
                    DataColumn(label: Text('Location')),
                    DataColumn(label: Text('Batch')),
                  ],
                  rows: [
                    for (final b in bags)
                      () {
                        final inv = inventory['${b['bagCode']}'];
                        final batch = inv == null ? null : mapOf(inv['batch']);
                        return DataRow(cells: [
                          DataCell(SelectableText('${b['bagCode']}')),
                          DataCell(Text(ml(b['volumeMl']))),
                          DataCell(Text(day(b['collectionDate']))),
                          DataCell(Text(bagChildName(donor, b['childId']))),
                          DataCell(Text('${b['label'] ?? '—'}')),
                          DataCell(inv == null
                              ? const Text('Not received')
                              : StatusBadge(storageStatusLabels['${inv['status']}'] ?? '${inv['status']}')),
                          DataCell(Text(inv == null ? '—' : [inv['facility'], inv['storageUnit']].whereType<Object>().join(' · '))),
                          DataCell(batch == null || batch['batchNumber'] == null
                              ? const Text('—')
                              : TextButton(
                                  onPressed: () => milkLinkGo(context, '${Modules.batches.path}/${batch['_id'] ?? batch['id']}'),
                                  child: Text('${batch['batchNumber']}'),
                                )),
                        ]);
                      }(),
                  ],
                ),
              ),
            ),
            if (asMaps(d['batches']).isNotEmpty)
              Panel(
                title: 'Milk batches using this donation',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (asMaps(d['batches']).any((bt) => bt['autoCreated'] == true && bt['status'] == 'Draft'))
                    const InfoBanner('Draft batches were created automatically when screening was cleared. '
                        'Open one to review its bottles, then start processing.'),
                  for (final bt in asMaps(d['batches']))
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(bt['autoCreated'] == true ? Icons.auto_awesome_outlined : Icons.science_outlined),
                      title: Text('${bt['batchNumber']}${bt['autoCreated'] == true ? ' · created automatically' : ''}'),
                      subtitle: Text('${bt['bottleCount'] ?? 0} bottle(s) · ${ml(bt['totalVolumeMl'])} · created ${when(bt['createdAt'])}'),
                      trailing: StatusBadge('${bt['status']}'),
                      onTap: () => milkLinkGo(context, '${Modules.batches.path}/${bt['_id'] ?? bt['id']}'),
                    ),
                ]),
              ),
          ],
          side: [
            Panel(
              title: 'History',
              child: StatusTimeline([
                for (final h in asMaps(d['statusHistory']))
                  TimelineStep(
                    '${h['from'] != null ? '${statusLabel('${h['from']}')} → ' : ''}${statusLabel('${h['to']}')}',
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

class _ScreeningDialog extends StatefulWidget {
  const _ScreeningDialog();

  @override
  State<_ScreeningDialog> createState() => _ScreeningDialogState();
}

class _ScreeningDialogState extends State<_ScreeningDialog> {
  String? _status;
  final _notes = TextEditingController();

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _status != null && _notes.text.trim().isNotEmpty;
    return AlertDialog(
      scrollable: true,
      title: const Text('Record screening decision'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const InfoBanner("Record the decision made under the milk bank's official screening protocol. "
              'Failed moves stored bags to Quarantine and cannot be reversed here.'),
          SegmentedButton<String>(
            emptySelectionAllowed: true,
            segments: const [
              ButtonSegment(value: 'Cleared', label: Text('Cleared'), icon: Icon(Icons.check)),
              ButtonSegment(value: 'Failed', label: Text('Failed'), icon: Icon(Icons.block)),
            ],
            selected: {if (_status != null) _status!},
            onSelectionChanged: (s) => setState(() => _status = s.isEmpty ? null : s.first),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLength: 1000,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Notes (required)'),
            onChanged: (_) => setState(() {}),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: valid ? () => Navigator.pop(context, {'screeningStatus': _status, 'notes': _notes.text.trim()}) : null,
          child: const Text('Save'),
        ),
      ],
    );
  }
}
