import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import '../../components/step_form.dart';

const scheduleStatuses = scheduleStatusFlow;

/// Path of the collection form, optionally for a scheduled pickup.
String collectionFormPath({String? scheduleId, String? donorId}) {
  final q = {if (scheduleId != null) 'scheduleId': scheduleId, if (donorId != null) 'donorId': donorId};
  return Uri(path: '/app/collections/new', queryParameters: q.isEmpty ? null : q).toString();
}

/// Bottom-sheet frame shared by the operations screens.
Widget opsSheet(BuildContext context, String title, List<Widget> children) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            ...children,
          ]),
        ),
      ),
    );

Future<T?> showOpsSheet<T>(BuildContext context, Widget child) =>
    showModalBottomSheet<T>(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => child);

/// Active outpost names; empty when none are managed (the form then takes free text).
Future<List<String>> outpostNames(ApiClient api) async {
  try {
    return [for (final o in asMaps((await api.get('/outposts')).data)) '${o['name']}'];
  } catch (_) {
    return const [];
  }
}

class OutpostField extends StatefulWidget {
  const OutpostField({super.key, required this.api, required this.controller});  final ApiClient api;
  final TextEditingController controller;

  @override
  State<OutpostField> createState() => _OutpostFieldState();
}

class _OutpostFieldState extends State<OutpostField> {
  List<String>? _names;

  @override
  void initState() {
    super.initState();
    outpostNames(widget.api).then((n) {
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

// ============================================================ schedules

class SchedulesMobile extends StatefulWidget {
  const SchedulesMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SchedulesMobile> createState() => _SchedulesMobileState();
}

class _SchedulesMobileState extends State<SchedulesMobile> {
  late final MobileListQuery _q = MobileListQuery.get(_api, '/schedules', sortKey: 'pickupAt', ascending: true);
  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() call, String done) => runAction(context, call, done, reload: _q.refresh);

  Future<void> _create() async {
    final body = await showOpsSheet<Map<String, dynamic>>(context, _ScheduleSheet(api: _api));
    if (body != null && mounted) await _run(() => _api.post('/schedules', body: body), 'Pickup scheduled.');
  }

  Future<void> _assign(Map<String, dynamic> s) async {
    final body = await showOpsSheet<Map<String, dynamic>>(context, _AssignPersonnelSheet(api: _api, schedule: s));
    if (body == null || !mounted) return;
    final manual = body.containsKey('manual');
    await _run(() => _api.post('/schedules/${s['_id']}/assign', body: body),
        manual ? 'Personnel assigned. They have no account, so contact them directly.' : 'Personnel assigned and notified.');
  }

  Future<void> _actions(Map<String, dynamic> s) async {
    final status = s['status'];
    final open = openScheduleStatuses.contains(status);
    final choice = await showActionSheet<String>(context, title: '${s['scheduleCode']} · ${s['donorName']}', actions: [
      if (status == 'Requested') const SheetAction('confirm', 'Confirm schedule', Icons.check),
      if (status == 'Requested') const SheetAction('reject', 'Reject request', Icons.block, destructive: true),
      if (open) const SheetAction('collect', 'Record collection', Icons.add_task),
      if (open && status != 'Requested')
        PickupPersonnel.of(s) == null
            ? const SheetAction('assign', 'Assign personnel', Icons.person_add_alt)
            : const SheetAction('assign', 'Change personnel', Icons.manage_accounts_outlined),
      if (open) const SheetAction('reschedule', 'Reschedule', Icons.event_repeat),
      if (status == 'Collected') const SheetAction('complete', 'Mark completed', Icons.task_alt),
      if (open) const SheetAction('missed', 'Mark missed', Icons.event_busy, destructive: true),
      if (open) const SheetAction('cancel', 'Cancel request', Icons.cancel_outlined, destructive: true),
    ]);
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'confirm':
        await _run(() => _api.post('/schedules/${s['_id']}/confirm'), 'Request confirmed. The donor was notified.');
      case 'complete':
        await _run(() => _api.post('/schedules/${s['_id']}/complete'), 'Collection completed. The donor was notified.');
      case 'collect':
        milkLinkGo(context, collectionFormPath(scheduleId: '${s['_id']}', donorId: '${s['donor']}'));
      case 'assign':
        await _assign(s);
      case 'reschedule':
        final at = await pickDateTime(context, initial: parseDate(s['pickupAt']));
        if (at == null || !mounted) return;
        final reason = await showReasonSheet(context, title: 'Reschedule pickup', message: 'New time: ${formatDateTime(at)}.', confirm: 'Reschedule');
        if (reason == null || !mounted) return;
        await _run(() => _api.post('/schedules/${s['_id']}/reschedule', body: {'pickupAt': at.toUtc().toIso8601String(), 'reason': reason}),
            'Pickup rescheduled.');
      default:
        final title = {'missed': 'Mark missed', 'reject': 'Reject request'}[choice] ?? 'Cancel request';
        final reason = await showReasonSheet(context, title: title, message: '${s['scheduleCode']} · ${s['donorName']}', confirm: title, destructive: true);
        if (reason == null || !mounted) return;
        await _run(() => _api.post('/schedules/${s['_id']}/$choice', body: {'reason': reason}), 'Schedule updated.');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.add), label: const Text('New schedule')),
      body: RecordList(
        query: _q,
        searchHint: 'Schedule code or donor',
        emptyMessage: 'No schedules found.',
        header: [
          Inset(OutlinedButton.icon(
            style: wideOutlined,
            onPressed: () => milkLinkGo(context, collectionFormPath()),
            icon: const Icon(Icons.add_task),
            label: const Text('Record a collection without a schedule'),
          )),
        ],
        filters: const [
          MobileFilter('status', 'Status', scheduleStatuses),
          MobileFilter('assignedToMe', 'Assignment', ['true'], labels: {'true': 'Assigned to me'}),
        ],
        sorts: const [MobileSort('pickupAt', 'Soonest first', ascending: true), MobileSort('pickupAt', 'Latest first')],
        itemBuilder: (context, s) {
          final actionable = openScheduleStatuses.contains(s['status']) || s['status'] == 'Collected';
          final who = PickupPersonnel.of(s);
          return RecordCard(
            title: '${s['donorName']}',
            subtitle: '${s['scheduleCode']} · ${collectionMethodOf(s) == 'DropOff' ? 'Drop-off' : 'Pickup'} · ${when(s['pickupAt'])}',
            status: '${s['status']}',
            lines: [
              (Icons.place_outlined, '${s['pickupAddress'] ?? ''}'),
              (Icons.phone_outlined, '${s['contactNumber'] ?? ''}'),
              if (s['outpost'] != null) (Icons.storefront_outlined, '${s['outpost']}'),
              if (who == null)
                (Icons.person_outline, 'Not assigned')
              else
                (who.hasAccount ? Icons.verified_user_outlined : Icons.person_outline, 'Assigned: ${who.detail}'),
            ],
            onActions: actionable ? () => _actions(s) : null,
          );
        },
      ),
    );
  }
}

/// Assigns pickup personnel: search an existing staff account, or enter a
/// collector who has no MilkLink account. Pops the request body for
/// POST /schedules/:id/assign, or null when dismissed.
class _AssignPersonnelSheet extends StatefulWidget {
  const _AssignPersonnelSheet({required this.api, required this.schedule});
  final ApiClient api;
  final Map<String, dynamic> schedule;

  @override
  State<_AssignPersonnelSheet> createState() => _AssignPersonnelSheetState();
}

class _AssignPersonnelSheetState extends State<_AssignPersonnelSheet> {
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

  @override
  Widget build(BuildContext context) {
    final current = _current;
    final currentId = '${mapOf(widget.schedule['assignedPersonnel'])['_id']}';
    return opsSheet(context, '${current == null ? 'Assign' : 'Change'} pickup personnel', [
      if (current != null) ...[
        Text('Currently assigned: ${current.detail}', style: Theme.of(context).textTheme.bodySmall),
        const SizedBox(height: 12),
      ],
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(value: false, label: Text('Existing account'), icon: Icon(Icons.manage_search)),
          ButtonSegment(value: true, label: Text('No account'), icon: Icon(Icons.edit_note)),
        ],
        selected: {_manual},
        onSelectionChanged: (v) => setState(() => _manual = v.first),
      ),
      const SizedBox(height: 12),
      if (_manual)
        Form(
          key: _form,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            const InfoBanner('Enter personnel without an account, such as hospital collection staff. '
                'No account is created and no app notification is sent. Contact them directly.'),
            const SizedBox(height: 8),
            TextFormField(
              controller: _name,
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
        )
      else ...[
        TextField(
          controller: _q,
          decoration: const InputDecoration(labelText: 'Search name, username, email or contact', prefixIcon: Icon(Icons.search)),
          onChanged: _onQuery,
          onSubmitted: (_) => _search(),
        ),
        SizedBox(height: 4, child: _loading ? const LinearProgressIndicator() : null),
        if (_error != null) ErrorBanner(_error!),
        if (_results.isEmpty && !_loading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 16),
            child: Text('No active staff with collection permission match. Choose "No account" to enter the personnel manually.'),
          ),
        for (final p in _results)
          ListTile(
            contentPadding: EdgeInsets.zero,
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
        const InfoBanner('The selected staff member is notified in MilkLink.'),
      ],
      const SizedBox(height: 12),
      FilledButton(style: wideButton, onPressed: _canSave ? _save : null, child: Text(current == null ? 'Assign' : 'Save assignment')),
    ]);
  }
}

class _ScheduleSheet extends StatefulWidget {
  const _ScheduleSheet({required this.api});
  final ApiClient api;

  @override
  State<_ScheduleSheet> createState() => _ScheduleSheetState();
}

class _ScheduleSheetState extends State<_ScheduleSheet> {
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
    return opsSheet(context, 'New pickup schedule', [
      DonorPicker(
        api: widget.api,
        selected: _donor,
        onSelected: (d) => setState(() {
          _donor = d;
          if (d != null && _address.text.isEmpty) _address.text = '${d['address'] ?? ''}';
        }),
      ),
      const SizedBox(height: 12),
      OutlinedButton.icon(
        style: wideOutlined,
        onPressed: () async {
          final w = await pickDateTime(context, initial: _when);
          if (w != null) setState(() => _when = w);
        },
        icon: const Icon(Icons.event),
        label: Text(_when == null ? 'Choose date and time *' : formatDateTime(_when)),
      ),
      const SizedBox(height: 12),
      OutpostField(api: widget.api, controller: _outpost),
      TextField(controller: _address, maxLength: 300, decoration: const InputDecoration(labelText: 'Pickup address')),
      TextField(controller: _contact, maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person (optional)')),
      TextField(controller: _notes, maxLength: 2000, decoration: const InputDecoration(labelText: 'Notes (optional)')),
      FilledButton(
        style: wideButton,
        onPressed: _donor == null || _when == null
            ? null
            : () => Navigator.pop(context, <String, dynamic>{
                  'donorId': _donor!['_id'],
                  'pickupAt': _when!.toUtc().toIso8601String(),
                  if (_opt(_address) != null) 'pickupAddress': _opt(_address),
                  if (_opt(_outpost) != null) 'outpost': _opt(_outpost),
                  if (_opt(_contact) != null) 'contactPerson': _opt(_contact),
                  if (_opt(_notes) != null) 'notes': _opt(_notes),
                }),
        child: const Text('Create schedule'),
      ),
    ]);
  }
}

// ============================================================ collection form

/// Records a collection as a step form: donor and details, bags, review.
/// A retried submit reuses the same Idempotency-Key, so it never creates a
/// second donation. Without a connection it can be queued on this device.
class CollectionFormMobile extends StatefulWidget {
  const CollectionFormMobile({super.key, required this.auth, this.scheduleId, this.donorId});
  final AuthController auth;
  final String? scheduleId;
  final String? donorId;

  @override
  State<CollectionFormMobile> createState() => _CollectionFormMobileState();
}

class _CollectionFormMobileState extends State<CollectionFormMobile> {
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
    }
  }

  /// Read-only outpost of the linked schedule, from its Outpost record.
  Widget _linkedOutpost(Map<String, dynamic> o) {
    final days = ((o['operatingDays'] as List?) ?? const []).join(', ');
    final details = [
      [o['address'], o['barangay'] == null ? null : 'Brgy. ${o['barangay']}'].where((x) => x != null && '$x'.isNotEmpty).join(', '),
      [days, o['operatingHours']].where((x) => x != null && '$x'.isNotEmpty).join(' '),
      o['contactNumber'],
    ].where((x) => x != null && '$x'.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InputDecorator(
        decoration: const InputDecoration(labelText: 'Outpost (from the collection request)', prefixIcon: Icon(Icons.storefront_outlined)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          Text('${o['name']}${o['active'] == false ? ' (inactive)' : ''}', style: Theme.of(context).textTheme.titleSmall),
          if (details.isNotEmpty) Text(details, style: Theme.of(context).textTheme.bodySmall),
        ]),
      ),
    );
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
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Donation ${data['donationCode']} recorded.')));
      milkLinkGo(context, '/app/donations/${data['_id']}');
    } on ApiException catch (e) {
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null && mounted) {
        final save = await showConfirmSheet(context,
            title: 'No connection',
            message: 'The collection was not sent. Save it on this device and send it automatically when the connection returns? '
                'Bag codes are generated when it syncs.',
            confirm: 'Save offline');
        if (save) {
          await queue.enqueue(
              id: _idempotencyKey, label: 'Collection for ${_donor!['fullName']}: ${_bags.length} bag(s), ${formatMl(_total)}', path: '/donations', body: body);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Saved on this device. It will sync automatically.')));
          milkLinkGo(context, Modules.sync.path);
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
    return StepForm(
      submitLabel: 'Save collection',
      submitting: _saving,
      error: _error,
      onSubmit: _submit,
      steps: [
        FormStep(
          title: 'Donor and collection',
          subtitle: widget.scheduleId != null ? 'Saving marks the linked pickup as Collected.' : null,
          check: () => _donor == null ? 'Choose the donor.' : null,
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_schedule != null)
              InfoBanner('Linked to ${_schedule!['scheduleCode']} (${collectionMethodOf(_schedule!) == 'DropOff' ? 'drop-off' : 'pickup'}). '
                  '${_declared.isEmpty ? 'No bags were declared.' : 'Declared: ${_declared.length} bag(s), ${formatMl(_declaredTotal)}.'}'),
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
            OutlinedButton.icon(
              style: wideOutlined,
              onPressed: () async {
                final w = await pickDateTime(context, initial: _collectedAt, future: false);
                if (w != null) setState(() => _collectedAt = w.isAfter(DateTime.now()) ? DateTime.now() : w);
              },
              icon: const Icon(Icons.schedule),
              label: Text('Collected: ${formatDateTime(_collectedAt)}'),
            ),
            const SizedBox(height: 12),
            // Shown only for the linked schedule's own Outpost record, read-only. Hidden for
            // unscheduled collections and schedules without an outpost (e.g. hospital pickup).
            if (_schedule?['outpostDetails'] is Map)
              _linkedOutpost(mapOf(_schedule!['outpostDetails'])),
            DropdownButtonFormField<String>(
              initialValue: _blood,
              decoration: const InputDecoration(labelText: 'Blood sample status'),
              items: bloodSampleStatuses.entries.map((e) => DropdownMenuItem(value: e.key, child: Text(e.value))).toList(),
              onChanged: (v) => setState(() => _blood = v ?? 'Pending'),
            ),
            const SizedBox(height: 12),
            TextFormField(controller: _location, maxLength: 200, decoration: const InputDecoration(labelText: 'Collection location (optional)')),
          ]),
        ),
        FormStep(
          title: 'Milk bags',
          subtitle: _declared.isEmpty
              ? 'Measure and enter each bag separately. Bag codes are generated on save.'
              : 'Bags start with the donor\'s estimates. Replace each with the measured volume.',
          check: () {
            if (_bags.isEmpty) return 'Add at least one bag.';
            if (_declared.isNotEmpty && !_measured) return 'Confirm that each bag was measured on receipt.';
            return null;
          },
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (_declared.isNotEmpty && _declared.length != _bags.length)
              InfoBanner('Received ${_bags.length} bag(s); the donor declared ${_declared.length}. The received bags are saved as the official count.',
                  icon: Icons.warning_amber_outlined),
            for (var i = 0; i < _bags.length; i++) _bagCard(i, _bags[i]),
            if (_declared.isNotEmpty)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _measured,
                onChanged: (v) => setState(() => _measured = v ?? false),
                title: const Text('I measured each bag on receipt'),
                subtitle: Text('Declared ${_declared.length} · ${formatMl(_declaredTotal)}\nReceived ${_bags.length} · ${formatMl(_total)}'),
              ),
            OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _bags.length >= 100 ? null : () => setState(() => _bags.add(BagEntry())),
              icon: const Icon(Icons.add),
              label: Text('Add bag (${_bags.length} · ${formatMl(_total)})'),
            ),
          ]),
        ),
        FormStep(
          title: 'Review and save',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FactList([
              ('Donor', _donor == null ? null : '${_donor!['fullName']} · ${_donor!['donorCode']}'),
              ('Collected', formatDateTime(_collectedAt)),
              ('Outpost', mapOf(_schedule?['outpostDetails'])['name']?.toString()),
              ('Blood sample', bloodSampleStatuses[_blood]),
              ('Bags', '${_bags.length} · total ${formatMl(_total)}'),
            ]),
            TextFormField(controller: _notes, maxLength: 2000, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),
        ),
      ],
    );
  }

  Widget _bagCard(int i, BagEntry bag) {
    final declared = i < _declared.length ? _declared[i] : null;
    return Card(
      key: ObjectKey(bag),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Bag ${i + 1}', style: Theme.of(context).textTheme.titleSmall),
                // Read-only: taken from the donor's registered children, never picked by staff.
                Text('Child: ${collectionChildName(_donor, schedule: _schedule)}', style: Theme.of(context).textTheme.bodySmall),
              ]),
            ),
            if (_bags.length > 1)
              IconButton(tooltip: 'Remove bag ${i + 1}', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bags.removeAt(i).dispose())),
          ]),
          TextFormField(
            controller: bag.volume,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Measured volume (mL) *',
              helperText: declared == null ? (_declared.isEmpty ? null : 'Not declared') : 'Declared ${formatMl(declared['volumeMl'] ?? 0)}',
            ),
            validator: bagVolumeError,
            onChanged: (_) => setState(() {}),
          ),
          TextFormField(controller: bag.label, maxLength: 200, decoration: const InputDecoration(labelText: 'Label (optional)', counterText: '')),
        ]),
      ),
    );
  }
}

// ============================================================ donations

class DonationsMobile extends StatefulWidget {
  const DonationsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<DonationsMobile> createState() => _DonationsMobileState();
}

class _DonationsMobileState extends State<DonationsMobile> {
  late final MobileListQuery _q = MobileListQuery.get(widget.auth.api, '/donations', sortKey: 'collectionDate');

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canCollect = widget.auth.user!.can(['collection.manage']);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canCollect
          ? FloatingActionButton.extended(
              onPressed: () => milkLinkGo(context, collectionFormPath()), icon: const Icon(Icons.add), label: const Text('Record collection'))
          : null,
      body: RecordList(
        query: _q,
        searchHint: 'Donation or bag code',
        emptyMessage: 'No donations found.',
        filters: const [
          MobileFilter('collectionStatus', 'Collection', ['Recorded', 'Received', 'Cancelled']),
          MobileFilter('screeningStatus', 'Screening', ['Pending', 'Cleared', 'Failed']),
        ],
        sorts: const [MobileSort('collectionDate', 'Newest first'), MobileSort('collectionDate', 'Oldest first', ascending: true)],
        itemBuilder: (context, r) {
          final d = mapOf(r['donor']);
          return RecordCard(
            title: '${r['donationCode']}',
            subtitle: '${d['firstName'] ?? ''} ${d['lastName'] ?? ''}'.trim(),
            status: '${r['collectionStatus']}',
            lines: [
              (Icons.event, '${day(r['collectionDate'])}${r['collectionOutpost'] == null ? '' : ' · ${r['collectionOutpost']}'}'),
              (Icons.water_drop_outlined, '${r['bagCount'] ?? 0} bags · ${ml(r['totalVolumeMl'])}'),
              (Icons.fact_check_outlined, 'Screening: ${statusLabel('${r['screeningStatus']}')}'),
            ],
            onTap: () => milkLinkGo(context, '/app/donations/${r['_id']}'),
          );
        },
      ),
    );
  }
}

class DonationDetailMobile extends StatefulWidget {
  const DonationDetailMobile({super.key, required this.auth, required this.id});
  final AuthController auth;
  final String id;

  @override
  State<DonationDetailMobile> createState() => _DonationDetailMobileState();
}

class _DonationDetailMobileState extends State<DonationDetailMobile> {
  bool _busy = false;
  ApiClient get _api => widget.auth.api;
  String get _base => '/donations/${widget.id}';

  Future<void> _run(Future<void> Function() call, String done, Future<void> Function() reload) async {
    setState(() => _busy = true);
    await runAction(context, call, done, reload: reload);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user!;
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await _api.get(_base)).data),
      builder: (context, d, reload) {
        final donor = mapOf(d['donor']);
        final details = mapOf(d['collectionDetails']);
        final inventory = {for (final i in asMaps(d['bagInventory'])) '${i['bagCode']}': i};
        return [
          if (_busy) const LinearProgressIndicator(),
          StatusCard(
            title: '${d['donationCode']}',
            status: '${d['collectionStatus']}',
            icon: Icons.inventory_2_outlined,
            message: '${donor['firstName'] ?? ''} ${donor['lastName'] ?? ''} · ${donor['donorCode'] ?? ''}\n'
                '${d['bagCount']} bags · ${ml(d['totalVolumeMl'])} · screening ${statusLabel('${d['screeningStatus']}').toLowerCase()}',
          ),
          if (d['collectionStatus'] == 'Recorded' && user.can(['storage.manage']))
            Inset(FilledButton.icon(
              style: wideButton,
              onPressed: _busy
                  ? null
                  : () async {
                      final body = await showOpsSheet<Map<String, dynamic>>(
                          context, _ReceiveSheet(api: _api, bags: asMaps(d['bags']), cleared: d['screeningStatus'] == 'Cleared'));
                      if (body == null) return;
                      setState(() => _busy = true);
                      try {
                        final auto = mapOf(mapOf((await _api.post('$_base/receive', body: body)).data)['autoBatch']);
                        final made = asMaps(auto['batches']);
                        if (mounted) {
                          ScaffoldMessenger.of(this.context).showSnackBar(SnackBar(
                            content: Text(made.isEmpty
                                ? 'Bags received into storage.'
                                : 'Bags received. Draft batch ${made.map((b) => b['batchNumber']).join(', ')} created.'),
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
              icon: const Icon(Icons.kitchen),
              label: const Text('Receive into storage'),
            )),
          if (d['screeningStatus'] == 'Pending' && user.can(['laboratory.manage', 'donors.manage']))
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _busy
                  ? null
                  : () async {
                      final body = await showOpsSheet<Map<String, dynamic>>(context, const _ScreeningSheet());
                      if (body == null) return;
                      setState(() => _busy = true);
                      try {
                        final auto = mapOf(mapOf((await _api.patch('$_base/screening', body: body)).data)['autoBatch']);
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
            )),
          if (details['signedWaiver'] == null && user.can(['collection.manage']))
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _busy
                  ? null
                  : () async {
                      final file = await pickDocument(context);
                      if (file != null) await _run(() => _api.multipart('$_base/waiver', fields: const {}, files: [file]), 'Signed waiver attached.', reload);
                    },
              icon: const Icon(Icons.upload_file),
              label: const Text('Attach signed waiver'),
            )),
          SectionCard(
            title: 'Collection',
            child: FactList([
              ('Collected', '${day(d['collectionDate'])} ${d['collectionTime'] ?? ''}'.trim()),
              ('Outpost', d['collectionOutpost']?.toString()),
              ('Location', details['location']?.toString()),
              ('Blood sample', bloodSampleStatuses[details['bloodSampleStatus']] ?? details['bloodSampleStatus']?.toString()),
              ('Recorded by', mapOf(details['recordedBy'])['fullName']?.toString()),
              ('Signed waiver', details['signedWaiver'] != null ? 'Attached' : 'Not attached'),
              ('Notes', details['notes']?.toString()),
            ]),
          ),
          SectionCard(
            title: 'Bags (${d['bagCount']}) · ${ml(d['totalVolumeMl'])}',
            child: Column(children: [
              for (final b in asMaps(d['bags']))
                () {
                  final inv = inventory['${b['bagCode']}'];
                  final batch = inv == null ? const <String, dynamic>{} : mapOf(inv['batch']);
                  final location = inv == null ? null : [inv['facility'], inv['storageUnit']].whereType<Object>().join(' · ');
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.water_drop_outlined),
                    title: SelectableText('${b['bagCode']} · ${ml(b['volumeMl'])}'),
                    subtitle: Text([
                      day(b['collectionDate']),
                      'Child: ${bagChildName(donor, b['childId'])}',
                      if (b['label'] != null) '${b['label']}',
                      inv == null ? 'Not received' : 'Location: ${location!.isEmpty ? '—' : location}',
                      if (batch['batchNumber'] != null) 'Batch ${batch['batchNumber']}',
                    ].join('\n')),
                    isThreeLine: true,
                    trailing: inv == null ? null : StatusBadge(storageStatusLabels['${inv['status']}'] ?? '${inv['status']}'),
                    onTap: batch['batchNumber'] == null ? null : () => milkLinkGo(context, '${Modules.batches.path}/${batch['_id'] ?? batch['id']}'),
                  );
                }(),
            ]),
          ),
          if (asMaps(d['batches']).isNotEmpty)
            SectionCard(
              title: 'Milk batches',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (asMaps(d['batches']).any((bt) => bt['autoCreated'] == true && bt['status'] == 'Draft'))
                  const InfoBanner('Draft batches were created automatically when screening was cleared. Open one to review it, then start processing.'),
                for (final bt in asMaps(d['batches']))
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(bt['autoCreated'] == true ? Icons.auto_awesome_outlined : Icons.science_outlined),
                    title: Text('${bt['batchNumber']}${bt['autoCreated'] == true ? ' · created automatically' : ''}'),
                    subtitle: Text('${bt['bottleCount'] ?? 0} bottle(s) · ${ml(bt['totalVolumeMl'])}'),
                    trailing: StatusBadge('${bt['status']}'),
                    onTap: () => milkLinkGo(context, '${Modules.batches.path}/${bt['_id'] ?? bt['id']}'),
                  ),
              ]),
            ),
          SectionCard(
            title: 'History',
            child: ProgressTimeline([
              for (final h in asMaps(d['statusHistory']))
                TimelineStep(
                  '${h['from'] != null ? '${statusLabel('${h['from']}')} to ' : ''}${statusLabel('${h['to']}')}',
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

/// Storage units for a dropdown, those matching [purpose] first.
class StorageUnitField extends StatefulWidget {
  const StorageUnitField(
      {super.key, required this.api, required this.value, required this.onChanged, this.purpose, this.storageType, this.label = 'Storage unit'});
  final ApiClient api;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String? purpose;

  /// When set ('Unpasteurized' or 'Pasteurized'), only active units of that type are listed.
  final String? storageType;
  final String label;

  @override
  State<StorageUnitField> createState() => _StorageUnitFieldState();
}

class _StorageUnitFieldState extends State<StorageUnitField> {
  List<Map<String, dynamic>> _units = [];
  String? _error;

  @override
  void initState() {
    super.initState();
    widget.api.get('/storage-units', query: widget.storageType == null ? null : {'storageType': widget.storageType!}).then((r) {
      if (mounted) setState(() => _units = asMaps(r.data));
    }).catchError((Object e) {
      if (mounted) setState(() => _error = errorText(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    int rank(Map u) => u['purpose'] == widget.purpose ? 0 : 1;
    final units = [..._units]..sort((a, b) => rank(a).compareTo(rank(b)));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (_error != null) ErrorBanner(_error!),
      if (widget.storageType != null && _error == null && _units.isEmpty)
        InfoBanner('No active ${widget.storageType} storage unit exists. An admin must first configure one.'),
      DropdownButtonFormField<String>(
        initialValue: widget.value,
        isExpanded: true,
        decoration: InputDecoration(labelText: widget.label),
        items: [
          for (final u in units)
            DropdownMenuItem(
              value: '${u['_id']}',
              child: Text(widget.storageType == null
                  ? '${u['code']} · ${u['name']} (${u['facility']}, ${u['purpose']})'
                  : '${u['code']} · ${u['name']} · ${u['remainingMl'] == null ? 'no capacity set' : '${ml(u['remainingMl'])} free'}'),
            ),
        ],
        onChanged: widget.onChanged,
      ),
    ]);
  }
}

class _ReceiveSheet extends StatefulWidget {
  const _ReceiveSheet({required this.api, required this.bags, required this.cleared});
  final ApiClient api;
  final List<Map<String, dynamic>> bags;
  final bool cleared;

  @override
  State<_ReceiveSheet> createState() => _ReceiveSheetState();
}

class _ReceiveSheetState extends State<_ReceiveSheet> {
  String? _unitId;
  final _remarks = TextEditingController();

  @override
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return opsSheet(context, 'Receive into storage', [
      InfoBanner(widget.cleared
          ? 'Screening is already cleared: the bags go to the pasteurization freezer and into a Draft batch. '
              'A link to the batch appears after you save.'
          : 'Each bag becomes an inventory record with status Pending Screening.'),
      Text('${widget.bags.length} bag(s) · ${ml(widget.bags.fold<num>(0, (s, b) => s + ((b['volumeMl'] as num?) ?? 0)))}',
          style: Theme.of(context).textTheme.titleSmall),
      for (final b in widget.bags)
        ListTile(
          dense: true,
          contentPadding: EdgeInsets.zero,
          leading: const Icon(Icons.water_drop_outlined),
          title: Text('${b['bagCode']}'),
          trailing: Text(ml(b['volumeMl'])),
        ),
      StorageUnitField(
          api: widget.api, value: _unitId, purpose: 'PendingScreening', storageType: 'Unpasteurized', onChanged: (v) => setState(() => _unitId = v)),
      const Text('The whole collection goes into one fridge with enough room. Expiration is 14 days after the earliest expression date.'),
      TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
      FilledButton(
        style: wideButton,
        onPressed: _unitId == null
            ? null
            : () => Navigator.pop(context, <String, dynamic>{'storageUnitId': _unitId, if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim()}),
        child: const Text('Receive'),
      ),
    ]);
  }
}

class _ScreeningSheet extends StatefulWidget {
  const _ScreeningSheet();

  @override
  State<_ScreeningSheet> createState() => _ScreeningSheetState();
}

class _ScreeningSheetState extends State<_ScreeningSheet> {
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
    return opsSheet(context, 'Record screening decision', [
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
      FilledButton(
        style: wideButton,
        onPressed: valid ? () => Navigator.pop(context, <String, dynamic>{'screeningStatus': _status, 'notes': _notes.text.trim()}) : null,
        child: const Text('Save'),
      ),
    ]);
  }
}
