import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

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
        const DropdownMenuItem<String?>(value: null, child: Text('â€”')),
        for (final n in names) DropdownMenuItem<String?>(value: n, child: Text(n)),
      ],
      onChanged: (v) => widget.controller.text = v ?? '',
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
    try {
      final people = asMaps((await _api.get('/schedules/personnel')).data);
      if (!mounted) return;
      final chosen = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: Text('Assign pickup personnel Â· ${s['scheduleCode']}'),
          children: [
            if (people.isEmpty) const Padding(padding: EdgeInsets.all(16), child: Text('No collection staff are available.')),
            for (final p in people)
              SimpleDialogOption(onPressed: () => Navigator.pop(ctx, '${p['_id']}'), child: Text('${p['fullName']} (${p['role']})')),
          ],
        ),
      );
      if (chosen != null) await _run(() => _api.post('/schedules/${s['_id']}/assign', body: {'personnelId': chosen}), 'Personnel assigned.');
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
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
        title: title, message: '${s['scheduleCode']} Â· ${s['donorName']}', confirm: title, requireReason: true, destructive: true);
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
            TableCol('Assigned', (r) => Text('${mapOf(r['assignedPersonnel'])['fullName'] ?? '—'}'),
                text: (r) => '${mapOf(r['assignedPersonnel'])['fullName'] ?? ''}'),
            TableCol.status('Status', 'status', sortKey: 'status'),
          ],
          rowActions: [
            RowAction('Confirm schedule', Icons.check, (r) => _run(() => _api.post('/schedules/${r['_id']}/confirm'), 'Request confirmed. The donor was notified.'),
                visible: (r) => r['status'] == 'Requested'),
            RowAction('Reject request', Icons.block, (r) => _close(r, 'reject', 'Reject request'),
                visible: (r) => r['status'] == 'Requested', destructive: true),
            RowAction('Assign personnel', Icons.person_add_alt, _assign, visible: (r) => open(r) && r['status'] != 'Requested'),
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
    if (_donor == null) {
      setState(() => _error = 'Choose the donor.');
      return;
    }
    if (!_form.currentState!.validate()) return;
    final ok = await confirmDialog(context,
        title: 'Save collection?',
        message: '${_bags.length} bag(s), total ${formatMl(_total)}, for ${_donor!['fullName']}. Bag codes are generated on save.',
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
    final children = asMaps(_donor?['children']);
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
                FormSpan(_OutpostField(api: widget.auth.api, controller: _outpost)),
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
            title: 'Milk bags (${_bags.length}) Â· total ${formatMl(_total)}',
            trailing: TextButton.icon(
              onPressed: _bags.length >= 100 ? null : () => setState(() => _bags.add(BagEntry())),
              icon: const Icon(Icons.add),
              label: const Text('Add bag'),
            ),
            child: Column(children: [for (var i = 0; i < _bags.length; i++) _bagRow(i, _bags[i], children)]),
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

  Widget _bagRow(int i, BagEntry bag, List<Map<String, dynamic>> children) {
    return Padding(
      key: ObjectKey(bag),
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(width: 64, child: Padding(padding: const EdgeInsets.only(top: 16), child: Text('Bag ${i + 1}'))),
        SizedBox(
          width: 160,
          child: TextFormField(
            controller: bag.volume,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: const InputDecoration(labelText: 'Volume (mL)'),
            validator: bagVolumeError,
            onChanged: (_) => setState(() {}),
          ),
        ),
        const SizedBox(width: 12),
        if (children.isNotEmpty) ...[
          SizedBox(
            width: 220,
            child: DropdownButtonFormField<String?>(
              initialValue: bag.childId,
              decoration: const InputDecoration(labelText: 'Child (optional)'),
              items: [
                const DropdownMenuItem(value: null, child: Text('â€”')),
                ...children.map((c) => DropdownMenuItem(value: '${c['_id']}', child: Text('${c['name']}'))),
              ],
              onChanged: (v) => bag.childId = v,
            ),
          ),
          const SizedBox(width: 12),
        ],
        Expanded(
          child: TextFormField(controller: bag.label, maxLength: 200, decoration: const InputDecoration(labelText: 'Label (optional)', counterText: '')),
        ),
        if (_bags.length > 1)
          IconButton(tooltip: 'Remove bag', icon: const Icon(Icons.delete_outline), onPressed: () => setState(() => _bags.removeAt(i).dispose())),
      ]),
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
        final childNames = {for (final c in asMaps(donor['children'])) '${c['_id']}': '${c['name']}'};
        final bags = asMaps(d['bags']);
        return DetailWorkspace(
          title: '${d['donationCode']}',
          subtitle: '${donor['firstName'] ?? ''} ${donor['lastName'] ?? ''} Â· ${donor['donorCode'] ?? ''}',
          status: '${d['collectionStatus']}',
          onBack: () => milkLinkGo(context, Modules.donations.path),
          actions: [
            if (d['collectionStatus'] == 'Recorded' && user.can(['storage.manage']))
              FilledButton.icon(
                onPressed: _busy
                    ? null
                    : () async {
                        final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _ReceiveDialog(api: _api));
                        if (body != null) await _run(reload, () => _api.post('/donations/${widget.id}/receive', body: body), 'Bags received into storage.');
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
                        if (body != null) await _run(reload, () => _api.patch('/donations/${widget.id}/screening', body: body), 'Screening status saved.');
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
              title: 'Bags (${d['bagCount']}) Â· ${ml(d['totalVolumeMl'])}',
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: DataTable(
                  columns: const [
                    DataColumn(label: Text('Bag code')),
                    DataColumn(label: Text('Volume'), numeric: true),
                    DataColumn(label: Text('Collected')),
                    DataColumn(label: Text('Child')),
                    DataColumn(label: Text('Label')),
                  ],
                  rows: [
                    for (final b in bags)
                      DataRow(cells: [
                        DataCell(SelectableText('${b['bagCode']}')),
                        DataCell(Text(ml(b['volumeMl']))),
                        DataCell(Text(day(b['collectionDate']))),
                        DataCell(Text(childNames['${b['childId']}'] ?? 'â€”')),
                        DataCell(Text('${b['label'] ?? 'â€”'}')),
                      ]),
                  ],
                ),
              ),
            ),
          ],
          side: [
            Panel(
              title: 'History',
              child: StatusTimeline([
                for (final h in asMaps(d['statusHistory']))
                  TimelineStep(
                    '${h['from'] != null ? '${statusLabel('${h['from']}')} â†’ ' : ''}${statusLabel('${h['to']}')}',
                    done: true,
                    at: parseDate(h['at']),
                    note: [if (h['by'] is Map) '${h['by']['fullName']}', if (h['note'] != null) '${h['note']}'].join(' Â· '),
                  ),
              ]),
            ),
          ],
        );
      },
    );
  }
}

class _ReceiveDialog extends StatefulWidget {
  const _ReceiveDialog({required this.api});
  final ApiClient api;

  @override
  State<_ReceiveDialog> createState() => _ReceiveDialogState();
}

class _ReceiveDialogState extends State<_ReceiveDialog> {
  List<Map<String, dynamic>> _units = [];
  String? _unitId;
  final _remarks = TextEditingController();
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
  void dispose() {
    _remarks.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Units meant for pending screening are listed first.
    int rank(Map u) => u['purpose'] == 'PendingScreening' ? 0 : 1;
    final sorted = [..._units]..sort((a, b) => rank(a).compareTo(rank(b)));
    return AlertDialog(
      scrollable: true,
      title: const Text('Receive into storage'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const InfoBanner('Each bag becomes an inventory record with status Pending Screening.'),
          if (_error != null) ErrorBanner(_error!),
          DropdownButtonFormField<String>(
            initialValue: _unitId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Storage unit'),
            items: [
              for (final u in sorted)
                DropdownMenuItem(value: '${u['_id']}', child: Text('${u['code']} Â· ${u['name']} (${u['facility']}, ${u['purpose']})')),
            ],
            onChanged: (v) => setState(() => _unitId = v),
          ),
          TextField(controller: _remarks, maxLength: 1000, decoration: const InputDecoration(labelText: 'Remarks (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _unitId == null
              ? null
              : () => Navigator.pop(context, {
                    'storageUnitId': _unitId,
                    if (_remarks.text.trim().isNotEmpty) 'remarks': _remarks.text.trim(),
                  }),
          child: const Text('Receive'),
        ),
      ],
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
