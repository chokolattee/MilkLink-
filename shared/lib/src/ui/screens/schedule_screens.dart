import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../api/api_client.dart';
import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

/// Donor portal: request pickups, manage upcoming ones, and see donation history.
class MyDonationsScreen extends StatefulWidget {
  const MyDonationsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MyDonationsScreen> createState() => _MyDonationsScreenState();
}

class _MyDonationsScreenState extends State<MyDonationsScreen> {
  List<Map<String, dynamic>> _schedules = [];
  List<Map<String, dynamic>> _donations = [];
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
      final results = await Future.wait([widget.auth.api.get('/schedules/mine'), widget.auth.api.get('/donations/mine')]);
      setState(() {
        _schedules = asMaps(results[0].data);
        _donations = asMaps(results[1].data);
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _request() async {
    final input = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _PickupRequestDialog());
    if (input == null) return;
    final key = uuidV4();
    try {
      await widget.auth.api.post('/schedules', body: input, headers: {'Idempotency-Key': key});
      if (mounted) showSnack(context, 'Pickup requested. The milk bank will confirm it.');
      await _load();
    } on ApiException catch (e) {
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null) {
        await queue.enqueue(id: key, label: 'Pickup request for ${input['pickupAt'] ?? 'a new date'}', path: '/schedules', body: input);
        if (mounted) showSnack(context, 'No connection. The request is saved on this device and will be sent automatically.');
        return;
      }
      if (mounted) showSnack(context, errorText(e));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _reschedule(Map<String, dynamic> s) async {
    final when = await pickDateTime(context, initial: parseDate(s['pickupAt']));
    if (when == null || !mounted) return;
    final reason = await askReason(context, title: 'Why move this pickup?');
    if (reason == null) return;
    try {
      await widget.auth.api.post('/schedules/${s['_id']}/reschedule', body: {'pickupAt': when.toUtc().toIso8601String(), 'reason': reason});
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _cancel(Map<String, dynamic> s) async {
    final reason = await askReason(context, title: 'Cancel this pickup?', confirm: 'Cancel pickup');
    if (reason == null) return;
    try {
      await widget.auth.api.post('/schedules/${s['_id']}/cancel', body: {'reason': reason});
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final upcoming = _schedules.where((s) => openScheduleStatuses.contains(s['status'])).toList();
    final total = _donations.fold<num>(0, (sum, d) => sum + ((d['totalVolumeMl'] as num?) ?? 0));
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: Text('My donations', style: Theme.of(context).textTheme.headlineMedium)),
          ElevatedButton.icon(onPressed: _request, icon: const Icon(Icons.add), label: const Text('Request pickup')),
        ]),
        const SizedBox(height: 12),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ErrorBanner(_error!),
        Text('Total donated: ${formatMl(total)} in ${_donations.length} donation(s)'),
        const SizedBox(height: 16),
        Text('Upcoming pickups', style: Theme.of(context).textTheme.titleLarge),
        if (!_loading && upcoming.isEmpty) const EmptyState('No upcoming pickups.', icon: Icons.event_available),
        ...upcoming.map((s) => Card(
              child: ListTile(
                title: Text(formatDateTime(parseDate(s['pickupAt']))),
                subtitle: Text([
                  s['pickupAddress'],
                  if (s['assignedPersonnel'] is Map) 'Staff: ${s['assignedPersonnel']['fullName']}',
                ].join('\n')),
                isThreeLine: s['assignedPersonnel'] is Map,
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  StatusBadge('${s['status']}'),
                  PopupMenuButton<String>(
                    onSelected: (v) => v == 'move' ? _reschedule(s) : _cancel(s),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'move', child: Text('Reschedule')),
                      PopupMenuItem(value: 'cancel', child: Text('Cancel')),
                    ],
                  ),
                ]),
              ),
            )),
        const SizedBox(height: 16),
        Text('Donation history', style: Theme.of(context).textTheme.titleLarge),
        if (!_loading && _donations.isEmpty) const EmptyState('No donations recorded yet.'),
        ..._donations.map((d) => Card(
              child: ExpansionTile(
                title: Text('${d['donationCode']} · ${formatMl(d['totalVolumeMl'])}'),
                subtitle: Text('${formatDate(parseDate(d['collectionDate']))} · ${d['bagCount']} bag(s)'),
                trailing: StatusBadge('${d['collectionStatus']}'),
                children: asMaps(d['bags'])
                    .map((b) => ListTile(dense: true, title: Text('${b['bagCode']}'), trailing: Text(formatMl(b['volumeMl']))))
                    .toList(),
              ),
            )),
      ]),
    );
  }
}

class _PickupRequestDialog extends StatefulWidget {
  const _PickupRequestDialog();

  @override
  State<_PickupRequestDialog> createState() => _PickupRequestDialogState();
}

class _PickupRequestDialogState extends State<_PickupRequestDialog> {
  DateTime? _when;
  final _address = TextEditingController();
  final _notes = TextEditingController();

  @override
  void dispose() {
    _address.dispose();
    _notes.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Request a milk pickup'),
      content: SizedBox(
        width: 420,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: const Icon(Icons.event),
            title: Text(_when == null ? 'Choose date and time' : formatDateTime(_when)),
            onTap: () async {
              final w = await pickDateTime(context, initial: _when);
              if (w != null) setState(() => _when = w);
            },
          ),
          TextField(controller: _address, maxLength: 300, decoration: const InputDecoration(labelText: 'Pickup address (blank = my registered address)')),
          TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes for the pickup staff (optional)')),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
          onPressed: _when == null
              ? null
              : () => Navigator.pop(context, {
                    'pickupAt': _when!.toUtc().toIso8601String(),
                    if (_address.text.trim().isNotEmpty) 'pickupAddress': _address.text.trim(),
                    if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                  }),
          child: const Text('Request'),
        ),
      ],
    );
  }
}

/// Staff: all pickup schedules in the user's outposts.
class SchedulesScreen extends StatefulWidget {
  const SchedulesScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SchedulesScreen> createState() => _SchedulesScreenState();
}

class _SchedulesScreenState extends State<SchedulesScreen> {
  List<Map<String, dynamic>> _items = [];
  String? _status;
  bool _mine = false;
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
      final r = await widget.auth.api.get('/schedules', query: {
        'limit': '100',
        'status': _status,
        if (_mine) 'assignedToMe': 'true',
      });
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    try {
      await action();
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _create() async {
    final input = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => _StaffScheduleDialog(auth: widget.auth));
    if (input != null) await _run(() => widget.auth.api.post('/schedules', body: input));
  }

  Future<void> _assign(Map<String, dynamic> s) async {
    try {
      final r = await widget.auth.api.get('/schedules/personnel');
      if (!mounted) return;
      final people = asMaps(r.data);
      final chosen = await showDialog<String>(
        context: context,
        builder: (ctx) => SimpleDialog(
          title: const Text('Assign pickup personnel'),
          children: people
              .map((p) => SimpleDialogOption(onPressed: () => Navigator.pop(ctx, '${p['_id']}'), child: Text('${p['fullName']} (${p['role']})')))
              .toList(),
        ),
      );
      if (chosen != null) await _run(() => widget.auth.api.post('/schedules/${s['_id']}/assign', body: {'personnelId': chosen}));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _action(String action, Map<String, dynamic> s) async {
    final id = s['_id'];
    switch (action) {
      case 'confirm':
        await _run(() => widget.auth.api.post('/schedules/$id/confirm'));
      case 'assign':
        await _assign(s);
      case 'reschedule':
        final when = await pickDateTime(context, initial: parseDate(s['pickupAt']));
        if (when == null || !mounted) return;
        final reason = await askReason(context, title: 'Reason for rescheduling');
        if (reason != null) {
          await _run(() => widget.auth.api.post('/schedules/$id/reschedule', body: {'pickupAt': when.toUtc().toIso8601String(), 'reason': reason}));
        }
      case 'cancel':
        final reason = await askReason(context, title: 'Cancel pickup', confirm: 'Cancel pickup');
        if (reason != null) await _run(() => widget.auth.api.post('/schedules/$id/cancel', body: {'reason': reason}));
      case 'missed':
        final reason = await askReason(context, title: 'Mark as missed', confirm: 'Mark missed');
        if (reason != null) await _run(() => widget.auth.api.post('/schedules/$id/missed', body: {'reason': reason}));
      case 'collect':
        context.go(Uri(path: '/app/collections/new', queryParameters: {'scheduleId': '$id', 'donorId': '${s['donor']}'}).toString());
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(onPressed: _create, icon: const Icon(Icons.add), label: const Text('New schedule')),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Text('Pickup schedules', style: Theme.of(context).textTheme.headlineMedium),
          const SizedBox(height: 8),
          Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String?>(
                initialValue: _status,
                decoration: const InputDecoration(labelText: 'Status'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('All')),
                  ...[...openScheduleStatuses, 'Collected', 'Cancelled', 'Missed'].map((s) => DropdownMenuItem(value: s, child: Text(s))),
                ],
                onChanged: (v) {
                  _status = v;
                  _load();
                },
              ),
            ),
            FilterChip(
              label: const Text('Assigned to me'),
              selected: _mine,
              onSelected: (v) {
                _mine = v;
                _load();
              },
            ),
          ]),
          const SizedBox(height: 8),
          if (_loading) const LinearProgressIndicator(),
          if (_error != null) ErrorBanner(_error!),
          if (!_loading && _items.isEmpty) const EmptyState('No schedules found.', icon: Icons.event_busy),
          ..._items.map((s) {
            final open = openScheduleStatuses.contains(s['status']);
            return Card(
              child: ListTile(
                title: Text('${s['scheduleCode']} · ${s['donorName']}'),
                subtitle: Text([
                  formatDateTime(parseDate(s['pickupAt'])),
                  '${s['pickupAddress']}',
                  '${s['contactNumber']}${s['outpost'] != null ? ' · ${s['outpost']}' : ''}',
                  if (s['assignedPersonnel'] is Map) 'Assigned: ${s['assignedPersonnel']['fullName']}',
                ].join('\n')),
                isThreeLine: true,
                trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                  StatusBadge('${s['status']}'),
                  if (open)
                    PopupMenuButton<String>(
                      onSelected: (v) => _action(v, s),
                      itemBuilder: (_) => [
                        if (s['status'] == 'Requested') const PopupMenuItem(value: 'confirm', child: Text('Confirm')),
                        const PopupMenuItem(value: 'assign', child: Text('Assign personnel')),
                        const PopupMenuItem(value: 'collect', child: Text('Record collection')),
                        const PopupMenuItem(value: 'reschedule', child: Text('Reschedule')),
                        const PopupMenuItem(value: 'missed', child: Text('Mark missed')),
                        const PopupMenuItem(value: 'cancel', child: Text('Cancel')),
                      ],
                    ),
                ]),
              ),
            );
          }),
          const SizedBox(height: 72),
        ]),
      ),
    );
  }
}

class _StaffScheduleDialog extends StatefulWidget {
  const _StaffScheduleDialog({required this.auth});
  final AuthController auth;

  @override
  State<_StaffScheduleDialog> createState() => _StaffScheduleDialogState();
}

class _StaffScheduleDialogState extends State<_StaffScheduleDialog> {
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
        width: 480,
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            DonorPicker(
              api: widget.auth.api,
              selected: _donor,
              onSelected: (d) => setState(() {
                _donor = d;
                if (d != null && _address.text.isEmpty) _address.text = '${d['address'] ?? ''}';
              }),
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.event),
              title: Text(_when == null ? 'Choose date and time' : formatDateTime(_when)),
              onTap: () async {
                final w = await pickDateTime(context, initial: _when);
                if (w != null) setState(() => _when = w);
              },
            ),
            TextField(controller: _address, maxLength: 300, decoration: const InputDecoration(labelText: 'Pickup address')),
            TextField(controller: _outpost, maxLength: 100, decoration: const InputDecoration(labelText: 'Outpost (optional)')),
            TextField(controller: _contact, maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person (optional)')),
            TextField(controller: _notes, maxLength: 2000, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)')),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(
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
