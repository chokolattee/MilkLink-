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

/// Records a collection as a step form: donor and details, the actual total
/// collected volume and its Unpasteurized fridge, review. The donation itself
/// becomes the inventory record (no bags).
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
  /// Actual total collected volume as measured on receipt. It is stored apart
  /// from the donor's estimate and is the basis for inventory and batches.
  final _volume = TextEditingController();
  String _unit = 'mL';
  String? _fridgeId;
  bool _saving = false;
  String? _error;

  // Linked schedule and the donor's estimate (never saved as collected).
  Map<String, dynamic>? _schedule;
  num _declaredTotal = 0;
  bool _measured = false;

  @override
  void initState() {
    super.initState();
    if (widget.donorId != null) _loadDonor(widget.donorId!);
    if (widget.scheduleId != null) _loadSchedule(widget.scheduleId!);
  }

  /// Prefills location from the linked schedule and shows the donor's estimate.
  /// Staff always enter the measured total themselves.
  Future<void> _loadSchedule(String id) async {
    try {
      final s = mapOf((await widget.auth.api.get('/schedules/$id')).data);
      if (!mounted) return;
      setState(() {
        _schedule = s;
        _declaredTotal = (s['estimatedVolumeMl'] as num?) ?? 0;
        if (_location.text.isEmpty && s['pickupAddress'] != null) _location.text = '${s['pickupAddress']}'.characters.take(200).toString();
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
    for (final c in [_outpost, _location, _notes, _volume]) {
      c.dispose();
    }
    super.dispose();
  }

  num get _total => toMl(num.tryParse(_volume.text.trim()) ?? 0, _unit) ?? 0;
  String get _totalText => '${_volume.text.trim()} $_unit';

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
      'totalVolume': num.parse(_volume.text.trim()),
      'volumeUnit': _unit,
      'storageUnitId': _fridgeId,
    };
    try {
      final r = await widget.auth.api.post('/donations', headers: {'Idempotency-Key': _idempotencyKey}, body: body);
      if (!mounted) return;
      final data = mapOf(r.data);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(data['milkStage'] == 'RawForPasteurization'
              ? 'Donation ${data['donationCode']} stored in Stage B.'
              : 'Donation ${data['donationCode']} stored in Stage A until the donor is Qualified.')));
      milkLinkGo(context, '/app/donations/${data['_id']}');
    } on ApiException catch (e) {
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null && mounted) {
        final save = await showConfirmSheet(context,
            title: 'No connection',
            message: 'The collection was not sent. Save it on this device and send it automatically when the connection returns? '
                'Codes are generated when it syncs.',
            confirm: 'Save offline');
        if (save) {
          await queue.enqueue(id: _idempotencyKey, label: 'Collection for ${_donor!['fullName']}: $_totalText', path: '/donations', body: body);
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
                  '${_declaredTotal <= 0 ? 'No estimate was given.' : 'Donor estimate: ${formatMl(_declaredTotal)}.'}'),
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
          title: 'Actual collected volume',
          subtitle: 'Measure the milk on receipt and enter the total.',
          check: () {
            final e = totalVolumeError(_volume.text);
            if (e != null) return e;
            if (_declaredTotal > 0 && !_measured) return 'Confirm that the total was measured on receipt.';
            if (_fridgeId == null) return 'Choose the Unpasteurized fridge the milk is stored in.';
            return null;
          },
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // Read-only: taken from the donor's registered children, never picked by staff.
            Text('Child: ${collectionChildName(_donor, schedule: _schedule)}', style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: TextFormField(
                  controller: _volume,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: 'Measured total volume *',
                    helperText: _declaredTotal > 0 ? 'Donor estimate ${formatMl(_declaredTotal)}' : null,
                  ),
                  validator: totalVolumeError,
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 100,
                child: DropdownButtonFormField<String>(
                  initialValue: _unit,
                  decoration: const InputDecoration(labelText: 'Unit'),
                  items: [for (final u in volumeUnits) DropdownMenuItem(value: u, child: Text(u))],
                  onChanged: (v) => setState(() => _unit = v ?? 'mL'),
                ),
              ),
            ]),
            const SizedBox(height: 8),
            StorageUnitField(
              api: widget.auth.api,
              value: _fridgeId,
              storageType: 'Unpasteurized',
              label: 'Unpasteurized fridge *',
              onChanged: (v) => setState(() => _fridgeId = v),
            ),
            if (_declaredTotal > 0)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _measured,
                onChanged: (v) => setState(() => _measured = v ?? false),
                title: const Text('I measured the milk on receipt'),
                subtitle: Text('Estimated ${formatMl(_declaredTotal)} · Received ${formatMl(_total)}'),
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
              ('Donor estimate', _declaredTotal > 0 ? formatMl(_declaredTotal) : 'Not given'),
              ('Actual collected volume', _volume.text.trim().isEmpty ? null : _totalText),
            ]),
            TextFormField(controller: _notes, maxLength: 2000, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),
        ),
      ],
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
    final canPrint = canPrintBatchLabel(widget.auth.user!);
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: canCollect
          ? FloatingActionButton.extended(
              onPressed: () => milkLinkGo(context, collectionFormPath()), icon: const Icon(Icons.add), label: const Text('Record collection'))
          : null,
      body: RecordList(
        query: _q,
        searchHint: 'Donation code',
        emptyMessage: 'No donations found.',
        filters: const [
          MobileFilter('milkStage', 'Stage', milkStages, labels: milkStageLabels),
        ],
        sorts: const [MobileSort('collectionDate', 'Newest first'), MobileSort('collectionDate', 'Oldest first', ascending: true)],
        itemBuilder: (context, r) {
          final b = mapOf(r['batch']);
          final batches = b['batchNumber'] == null ? const <Map<String, dynamic>>[] : [b];
          return RecordCard(
            title: '${r['donationCode']}',
            subtitle: donorReferenceText(r['donor']),
            status: donationStageNames['${r['donationStage']}'] ?? '${r['donationStage']}',
            lines: [
              (Icons.event, '${day(r['collectionDate'])}${r['collectionOutpost'] == null ? '' : ' · ${r['collectionOutpost']}'}'),
              (Icons.water_drop_outlined, donationVolumeText(r)),
              (Icons.layers_outlined, milkStageLabel(r['milkStage'])),
              if (batches.isNotEmpty) (Icons.science_outlined, 'Batch ${b['batchNumber']}'),
            ],
            onTap: () => milkLinkGo(context, '/app/donations/${r['_id']}'),
            // Batch label shortcut: only donations already pasteurized into a batch have one.
            onActions: canPrint && batches.isNotEmpty ? () => _batchActions(batches) : null,
          );
        },
      ),
    );
  }

  /// The donation's batch (a donation belongs to at most one).
  void _batchActions(List<Map<String, dynamic>> batches) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final b in batches) ...[
              ListTile(title: Text('Batch ${b['batchNumber'] ?? ''}', style: Theme.of(sheet).textTheme.titleMedium)),
              ListTile(
                leading: const Icon(Icons.open_in_new),
                title: const Text('Open batch details'),
                onTap: () {
                  Navigator.pop(sheet);
                  milkLinkGo(context, '${Modules.batches.path}/${b['_id'] ?? b['id']}');
                },
              ),
              ListTile(
                leading: const Icon(Icons.print_outlined),
                title: const Text('Print batch label'),
                onTap: () {
                  Navigator.pop(sheet);
                  printBatchLabel(context, widget.auth.api, '${b['_id'] ?? b['id']}');
                },
              ),
            ],
          ]),
        ),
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
        final bt = mapOf(d['batch']);
        final stage = '${d['donationStage']}';
        // Volume corrections only before processing starts; the server enforces it.
        final canCorrect = user.canDo('donations', 'edit') &&
            bt.isEmpty &&
            d['inventoryState'] == 'InStock' &&
            (d['milkStage'] == 'RawAwaitingDonorScreening' || d['milkStage'] == 'RawForPasteurization');
        return [
          if (_busy) const LinearProgressIndicator(),
          StatusCard(
            title: '${d['donationCode']}',
            status: donationStageNames[stage] ?? stage,
            icon: Icons.inventory_2_outlined,
            message: '${donorReferenceText(donor)}\n${donationVolumeText(d)} · ${milkStageLabel(d['milkStage'])}',
          ),
          // The donation's permanent QR (opaque token, never ids or personal data).
          Inset(DonationQrCard(api: _api, donationId: widget.id)),
          if (canCorrect)
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _busy
                  ? null
                  : () async {
                      final body = await showOpsSheet<Map<String, dynamic>>(context, _CorrectVolumeSheet(donation: d));
                      if (body != null) await _run(() => _api.post('$_base/volume', body: body), 'Collected volume corrected.', reload);
                    },
              icon: const Icon(Icons.edit_outlined),
              label: const Text('Correct collected volume'),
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
              ('Donor estimate', d['estimatedVolumeMl'] == null ? 'Not given' : '${d['estimatedVolume']} ${d['estimatedVolumeUnit'] ?? 'mL'}'),
              ('Actual collected volume', donationVolumeText(d)),
              ('Child', donationChildName(donor, d['childId'])),
              ('Notes', details['notes']?.toString()),
            ]),
          ),
          // The donation itself is the inventory record (no bags).
          SectionCard(
            title: 'Inventory',
            child: FactList([
              ('Inventory stage', milkStageLabel(d['milkStage'])),
              ('State', inventoryStateLabel(d['inventoryState'])),
              ('Fridge', [d['facility'], d['storageUnit']].where((x) => x != null && '$x'.isNotEmpty).join(' / ')),
              ('Stored', when(d['storageDate'])),
              if (d['rawExpirationDate'] != null) ('Raw milk expires', day(d['rawExpirationDate'])),
              ('Assigned personnel', mapOf(d['assignedPersonnel'])['fullName']?.toString()),
            ]),
          ),
          if (bt.isNotEmpty)
            SectionCard(
              title: 'Milk batch',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.science_outlined),
                title: Text('${bt['batchNumber']}'),
                subtitle: Text('${bt['donationCount'] ?? '—'} donation(s) · ${ml(bt['totalVolumeMl'])} · ${milkStageLabel(bt['stage'])}'),
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  StatusBadge(batchStatusLabels['${bt['status']}'] ?? '${bt['status']}'),
                  // Same QR label as the batch details page.
                  if (canPrintBatchLabel(widget.auth.user!))
                    IconButton(
                      tooltip: 'Print batch label',
                      icon: const Icon(Icons.print_outlined),
                      onPressed: () => printBatchLabel(context, widget.auth.api, '${bt['_id'] ?? bt['id']}'),
                    ),
                ]),
                onTap: () => milkLinkGo(context, '${Modules.batches.path}/${bt['_id'] ?? bt['id']}'),
              ),
            ),
          if (asMaps(d['movements']).isNotEmpty)
            SectionCard(
              title: 'Processing and movement history',
              child: ProgressTimeline([
                for (final m in asMaps(d['movements']))
                  TimelineStep(
                    [
                      '${m['activity']}',
                      if (m['fromStage'] != null || m['toStage'] != null)
                        '${m['fromStage'] == null ? '' : '${milkStageLetters[m['fromStage']] ?? m['fromStage']} → '}${m['toStage'] == null ? 'out of stock' : milkStageLetters[m['toStage']] ?? m['toStage']}',
                    ].join(' · '),
                    done: true,
                    at: parseDate(m['at']),
                    note: [
                      if (m['quantityMl'] != null) ml(m['quantityMl']),
                      if (m['by'] is Map) '${m['by']['fullName']}',
                      if ((m['remarks'] ?? '').toString().isNotEmpty) '${m['remarks']}',
                    ].join(' · '),
                  ),
              ]),
            ),
          SectionCard(
            title: 'Stage history',
            child: ProgressTimeline([
              for (final h in asMaps(d['stageHistory']))
                TimelineStep(
                  '${h['from'] != null ? '${donationStageNames['${h['from']}'] ?? h['from']} to ' : ''}${donationStageNames['${h['to']}'] ?? h['to']}',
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

/// Corrects the actual collected volume of raw milk not yet in a batch. A
/// reason is required; the server records it and refuses once processing starts.
class _CorrectVolumeSheet extends StatefulWidget {
  const _CorrectVolumeSheet({required this.donation});
  final Map<String, dynamic> donation;

  @override
  State<_CorrectVolumeSheet> createState() => _CorrectVolumeSheetState();
}

class _CorrectVolumeSheetState extends State<_CorrectVolumeSheet> {
  late final _volume = TextEditingController(text: '${widget.donation['totalVolume'] ?? ''}');
  late String _unit = volumeUnits.contains('${widget.donation['volumeUnit']}') ? '${widget.donation['volumeUnit']}' : 'mL';
  final _reason = TextEditingController();

  @override
  void dispose() {
    _volume.dispose();
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = totalVolumeError(_volume.text) == null && _reason.text.trim().isNotEmpty;
    return opsSheet(context, 'Correct collected volume', [
      Text('Currently recorded: ${donationVolumeText(widget.donation)}'),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: TextField(
            controller: _volume,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Actual collected volume *', errorText: totalVolumeError(_volume.text)),
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 100,
          child: DropdownButtonFormField<String>(
            initialValue: _unit,
            decoration: const InputDecoration(labelText: 'Unit'),
            items: [for (final u in volumeUnits) DropdownMenuItem(value: u, child: Text(u))],
            onChanged: (v) => setState(() => _unit = v ?? 'mL'),
          ),
        ),
      ]),
      TextField(
        controller: _reason,
        maxLength: 500,
        decoration: const InputDecoration(labelText: 'Reason for the correction *'),
        onChanged: (_) => setState(() {}),
      ),
      FilledButton(
        style: wideButton,
        onPressed: valid
            ? () => Navigator.pop(context, <String, dynamic>{'totalVolume': num.parse(_volume.text.trim()), 'volumeUnit': _unit, 'reason': _reason.text.trim()})
            : null,
        child: const Text('Save correction'),
      ),
    ]);
  }
}
