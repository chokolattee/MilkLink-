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
  const OutpostField({super.key, required this.api, required this.controller});
  final ApiClient api;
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
        const DropdownMenuItem<String?>(value: null, child: Text('â€”')),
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
    try {
      final people = asMaps((await _api.get('/schedules/personnel')).data);
      if (!mounted) return;
      final chosen = await showActionSheet<String>(context, title: 'Assign pickup personnel', actions: [
        for (final p in people) SheetAction('${p['_id']}', '${p['fullName']}', Icons.person_outline, hint: '${p['role']}'),
      ]);
      if (chosen != null && mounted) await _run(() => _api.post('/schedules/${s['_id']}/assign', body: {'personnelId': chosen}), 'Personnel assigned.');
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  Future<void> _actions(Map<String, dynamic> s) async {
    final status = s['status'];
    final open = openScheduleStatuses.contains(status);
    final choice = await showActionSheet<String>(context, title: '${s['scheduleCode']} · ${s['donorName']}', actions: [
      if (status == 'Requested') const SheetAction('confirm', 'Confirm schedule', Icons.check),
      if (status == 'Requested') const SheetAction('reject', 'Reject request', Icons.block, destructive: true),
      if (open) const SheetAction('collect', 'Record collection', Icons.add_task),
      if (open && status != 'Requested') const SheetAction('assign', 'Assign personnel', Icons.person_add_alt),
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
          final who = mapOf(s['assignedPersonnel'])['fullName'];
          return RecordCard(
            title: '${s['donorName']}',
            subtitle: '${s['scheduleCode']} · ${collectionMethodOf(s) == 'DropOff' ? 'Drop-off' : 'Pickup'} · ${when(s['pickupAt'])}',
            status: '${s['status']}',
            lines: [
              (Icons.place_outlined, '${s['pickupAddress'] ?? ''}'),
              (Icons.phone_outlined, '${s['contactNumber'] ?? ''}'),
              if (s['outpost'] != null) (Icons.storefront_outlined, '${s['outpost']}'),
              (Icons.person_outline, who == null ? 'Not assigned' : 'Assigned: $who'),
            ],
            onActions: actionable ? () => _actions(s) : null,
          );
        },
      ),
    );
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

  @override
  void initState() {
    super.initState();
    if (widget.donorId != null) _loadDonor(widget.donorId!);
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
      if (_outpost.text.trim().isNotEmpty) 'outpost': _outpost.text.trim(),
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
    final children = asMaps(_donor?['children']);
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
            OutpostField(api: widget.auth.api, controller: _outpost),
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
          subtitle: 'Measure and enter each bag separately. Bag codes are generated on save.',
          check: () => _bags.isEmpty ? 'Add at least one bag.' : null,
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (var i = 0; i < _bags.length; i++) _bagCard(i, _bags[i], children),
            OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _bags.length >= 100 ? null : () => setState(() => _bags.add(BagEntry())),
              icon: const Icon(Icons.add),
              label: Text('Add bag (${_bags.length} Â· ${formatMl(_total)})'),
            ),
          ]),
        ),
        FormStep(
          title: 'Review and save',
          builder: (_) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FactList([
              ('Donor', _donor == null ? null : '${_donor!['fullName']} Â· ${_donor!['donorCode']}'),
              ('Collected', formatDateTime(_collectedAt)),
              ('Outpost', _outpost.text.trim()),
              ('Blood sample', bloodSampleStatuses[_blood]),
              ('Bags', '${_bags.length} Â· total ${formatMl(_total)}'),
            ]),
            TextFormField(controller: _notes, maxLength: 2000, maxLines: 3, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),
        ),
      ],
    );
  }

  Widget _bagCard(int i, BagEntry bag, List<Map<String, dynamic>> children) {
    return Card(
      key: ObjectKey(bag),
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Bag ${i + 1}', style: Theme.of(context).textTheme.titleSmall)),
            if (_bags.length > 1)
              IconButton(tooltip: 'Remove bag ${i + 1}', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bags.removeAt(i).dispose())),
          ]),
          TextFormField(
            controller: bag.volume,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Volume (mL) *'),
            validator: bagVolumeError,
            onChanged: (_) => setState(() {}),
          ),
          if (children.isNotEmpty)
            DropdownButtonFormField<String?>(
              initialValue: bag.childId,
              decoration: const InputDecoration(labelText: 'Child (optional)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('â€”')),
                ...children.map((c) => DropdownMenuItem(value: '${c['_id']}', child: Text('${c['name']}'))),
              ],
              onChanged: (v) => bag.childId = v,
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
              (Icons.event, '${day(r['collectionDate'])}${r['collectionOutpost'] == null ? '' : ' Â· ${r['collectionOutpost']}'}'),
              (Icons.water_drop_outlined, '${r['bagCount'] ?? 0} bags Â· ${ml(r['totalVolumeMl'])}'),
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
        final childNames = {for (final c in asMaps(donor['children'])) '${c['_id']}': '${c['name']}'};
        return [
          if (_busy) const LinearProgressIndicator(),
          StatusCard(
            title: '${d['donationCode']}',
            status: '${d['collectionStatus']}',
            icon: Icons.inventory_2_outlined,
            message: '${donor['firstName'] ?? ''} ${donor['lastName'] ?? ''} Â· ${donor['donorCode'] ?? ''}\n'
                '${d['bagCount']} bags Â· ${ml(d['totalVolumeMl'])} Â· screening ${statusLabel('${d['screeningStatus']}').toLowerCase()}',
          ),
          if (d['collectionStatus'] == 'Recorded' && user.can(['storage.manage']))
            Inset(FilledButton.icon(
              style: wideButton,
              onPressed: _busy
                  ? null
                  : () async {
                      final body = await showOpsSheet<Map<String, dynamic>>(context, _ReceiveSheet(api: _api));
                      if (body != null) await _run(() => _api.post('$_base/receive', body: body), 'Bags received into storage.', reload);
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
                      if (body != null) await _run(() => _api.patch('$_base/screening', body: body), 'Screening status saved.', reload);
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
            title: 'Bags (${d['bagCount']}) Â· ${ml(d['totalVolumeMl'])}',
            child: Column(children: [
              for (final b in asMaps(d['bags']))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.water_drop_outlined),
                  title: SelectableText('${b['bagCode']}'),
                  subtitle: Text([day(b['collectionDate']), if (childNames['${b['childId']}'] != null) childNames['${b['childId']}']!, if (b['label'] != null) '${b['label']}']
                      .join(' Â· ')),
                  trailing: Text(ml(b['volumeMl'])),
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
                  note: [if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' Â· '),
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
  const StorageUnitField({super.key, required this.api, required this.value, required this.onChanged, this.purpose, this.label = 'Storage unit'});
  final ApiClient api;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String? purpose;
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
    widget.api.get('/storage-units').then((r) {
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
      DropdownButtonFormField<String>(
        initialValue: widget.value,
        isExpanded: true,
        decoration: InputDecoration(labelText: widget.label),
        items: [for (final u in units) DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} Â· ${u['name']} (${u['facility']}, ${u['purpose']})'))],
        onChanged: widget.onChanged,
      ),
    ]);
  }
}

class _ReceiveSheet extends StatefulWidget {
  const _ReceiveSheet({required this.api});
  final ApiClient api;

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
      const InfoBanner('Each bag becomes an inventory record with status Pending Screening.'),
      StorageUnitField(api: widget.api, value: _unitId, purpose: 'PendingScreening', onChanged: (v) => setState(() => _unitId = v)),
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
