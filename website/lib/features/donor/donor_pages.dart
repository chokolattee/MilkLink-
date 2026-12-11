import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

const _openSchedule = ['Requested', 'Scheduled', 'Assigned', 'Rescheduled'];

/// Picks a future date and time on the desktop. Returns null when cancelled.
Future<DateTime?> pickFutureDateTime(BuildContext context, {DateTime? initial}) async {
  final now = DateTime.now();
  final start = initial ?? now.add(const Duration(days: 1));
  final d = await showDatePicker(
    context: context,
    initialDate: start.isBefore(now) ? now : start,
    firstDate: DateTime(now.year, now.month, now.day),
    lastDate: now.add(const Duration(days: 180)),
  );
  if (d == null || !context.mounted) return null;
  final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(start));
  if (t == null) return null;
  return DateTime(d.year, d.month, d.day, t.hour, t.minute);
}

// ============================================================ schedule

/// Donor's pickup schedule: request a pickup, reschedule or cancel an open one.
class MySchedulePage extends StatefulWidget {
  const MySchedulePage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MySchedulePage> createState() => _MySchedulePageState();
}

class _MySchedulePageState extends State<MySchedulePage> {
  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/schedules/mine',
    searchKeys: const ['scheduleCode', 'pickupAddress', 'outpost'],
    sortKey: 'pickupAt',
  )..load();

  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _act(Future<void> Function() call, String done) async {
    try {
      await call();
      if (mounted) showSnack(context, done);
      await _q.refresh();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _request() async {
    final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => const _PickupRequestDialog());
    if (body == null) return;
    final key = body.remove('_key') as String;
    await _act(() => _api.post('/schedules', body: body, headers: {'Idempotency-Key': key}),
        'Pickup requested. The Human Milk Bank will confirm the schedule.');
  }

  Future<void> _reschedule(RecordRow r) async {
    final at = await pickFutureDateTime(context, initial: parseDate(r['pickupAt']));
    if (at == null || !mounted) return;
    final reason = await showDecisionDialog(context,
        title: 'Reschedule pickup', message: 'New time: ${formatDateTime(at)}', confirm: 'Reschedule', requireReason: true);
    if (reason == null) return;
    await _act(() => _api.post('/schedules/${r['_id']}/reschedule', body: {'pickupAt': at.toUtc().toIso8601String(), 'reason': reason}),
        'Pickup rescheduled.');
  }

  Future<void> _cancel(RecordRow r) async {
    final reason = await showDecisionDialog(context,
        title: 'Cancel pickup ${r['scheduleCode']}?', message: 'Staff are notified.', confirm: 'Cancel pickup', requireReason: true, destructive: true);
    if (reason == null) return;
    await _act(() => _api.post('/schedules/${r['_id']}/cancel', body: {'reason': reason}), 'Pickup cancelled.');
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Donation Schedule',
      subtitle: 'Milk pickups and schedule updates.',
      actions: [FilledButton.icon(onPressed: _request, icon: const Icon(Icons.add), label: const Text('Request a pickup'))],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Reference or address',
          filters: const [FilterOption('status', 'Status', ['Requested', 'Scheduled', 'Assigned', 'Rescheduled', 'Collected', 'Cancelled', 'Missed'])],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No pickups yet.',
          columns: [
            TableCol.field('Reference', 'scheduleCode', sortKey: 'scheduleCode'),
            TableCol('Pickup', (r) => Text(when(r['pickupAt'])), sortKey: 'pickupAt', text: (r) => when(r['pickupAt'])),
            TableCol.field('Address', 'pickupAddress', flex: 2),
            TableCol('Collector', (r) => Text('${mapOf(r['assignedPersonnel'])['fullName'] ?? 'â€”'}'),
                text: (r) => '${mapOf(r['assignedPersonnel'])['fullName'] ?? ''}'),
            TableCol.status('Status', 'status', sortKey: 'status'),
          ],
          rowActions: [
            RowAction('Reschedule', Icons.edit_calendar_outlined, _reschedule, visible: (r) => _openSchedule.contains(r['status'])),
            RowAction('Cancel', Icons.event_busy_outlined, _cancel, visible: (r) => _openSchedule.contains(r['status']), destructive: true),
          ],
        ),
      ],
    );
  }
}

class _PickupRequestDialog extends StatefulWidget {
  const _PickupRequestDialog();

  @override
  State<_PickupRequestDialog> createState() => _PickupRequestDialogState();
}

class _PickupRequestDialogState extends State<_PickupRequestDialog> {
  final _key = uuidV4();
  final _address = TextEditingController();
  final _contact = TextEditingController();
  final _notes = TextEditingController();
  DateTime? _at;

  @override
  void dispose() {
    for (final c in [_address, _contact, _notes]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Request a milk pickup'),
      content: SizedBox(
        width: 560,
        child: FormGrid(maxColumns: 2, minFieldWidth: 240, children: [
          FormSpan(
            OutlinedButton.icon(
              icon: const Icon(Icons.schedule),
              label: Text(_at == null ? 'Choose pickup date and time' : formatDateTime(_at)),
              onPressed: () async {
                final at = await pickFutureDateTime(context, initial: _at);
                if (at != null) setState(() => _at = at);
              },
            ),
            span: 2,
          ),
          FormSpan(
            TextField(controller: _address, maxLength: 300, decoration: const InputDecoration(labelText: 'Pickup address (leave blank to use your address on record)')),
            span: 2,
          ),
          FormSpan(TextField(controller: _contact, maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person (optional)'))),
          FormSpan(TextField(controller: _notes, maxLength: 2000, decoration: const InputDecoration(labelText: 'Notes (optional)'))),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _at == null
              ? null
              : () => Navigator.pop(context, {
                    '_key': _key,
                    'pickupAt': _at!.toUtc().toIso8601String(),
                    if (_address.text.trim().isNotEmpty) 'pickupAddress': _address.text.trim(),
                    if (_contact.text.trim().isNotEmpty) 'contactPerson': _contact.text.trim(),
                    if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                  }),
          child: const Text('Request pickup'),
        ),
      ],
    );
  }
}

// ============================================================ donations

/// Donor's donations. [history] lists every donation; otherwise only those
/// still being processed (not yet received, or received and awaiting screening).
class MyDonationsPage extends StatefulWidget {
  const MyDonationsPage({super.key, required this.auth, this.history = false});
  final AuthController auth;
  final bool history;

  @override
  State<MyDonationsPage> createState() => _MyDonationsPageState();
}

bool _inProgress(Map<String, dynamic> d) =>
    d['collectionStatus'] == 'Recorded' || (d['collectionStatus'] == 'Received' && d['screeningStatus'] == 'Pending');

class _MyDonationsPageState extends State<MyDonationsPage> {
  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/donations/mine',
    searchKeys: const ['donationCode', 'collectionOutpost'],
    sortKey: 'collectionDate',
    keep: widget.history ? null : _inProgress,
  )..load();

  Map<String, dynamic>? _selected;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sel = _selected;
    final table = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterToolbar(
        query: _q,
        searchHint: 'Reference or outpost',
        filters: const [
          FilterOption('collectionStatus', 'Collection', ['Recorded', 'Received', 'Cancelled']),
          FilterOption('screeningStatus', 'Screening', ['Pending', 'Cleared', 'Failed']),
        ],
        actions: [OutlinedButton.icon(onPressed: _q.refresh, icon: const Icon(Icons.refresh), label: const Text('Refresh'))],
      ),
      PortalTable(
        query: _q,
        emptyMessage: widget.history ? 'No donations recorded yet.' : 'No donations are being processed right now.',
        onRowTap: (r) => setState(() => _selected = r),
        columns: [
          TableCol.field('Reference', 'donationCode', sortKey: 'donationCode'),
          TableCol('Collection date', (r) => Text(day(r['collectionDate'])), sortKey: 'collectionDate', text: (r) => day(r['collectionDate'])),
          TableCol.field('Bags', 'bagCount', sortKey: 'bagCount', numeric: true),
          TableCol('Volume', (r) => Text(ml(r['totalVolumeMl'])), sortKey: 'totalVolumeMl', numeric: true, text: (r) => ml(r['totalVolumeMl'])),
          TableCol.status('Collection', 'collectionStatus', sortKey: 'collectionStatus'),
          TableCol.status('Screening', 'screeningStatus', sortKey: 'screeningStatus'),
        ],
      ),
    ]);
    return PortalPage(
      title: widget.history ? 'Donation History' : 'My Donations',
      subtitle: widget.history
          ? 'Every donation recorded for you, with its collection and screening status.'
          : 'Donations still being received or screened. Completed ones move to Donation History.',
      children: [
        if (sel == null)
          table
        else
          PanelRow(flex: const [3, 2], minWidth: 380, children: [table, _detail(sel)]),
      ],
    );
  }

  Widget _detail(Map<String, dynamic> d) {
    final bags = asMaps(d['bags']);
    final received = d['collectionStatus'] == 'Received' || d['collectionStatus'] == 'Cancelled';
    final screened = d['screeningStatus'] != 'Pending';
    return Panel(
      title: 'Donation ${d['donationCode']}',
      trailing: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => setState(() => _selected = null)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        StatLine([('Bags', '${d['bagCount'] ?? 0}'), ('Volume', ml(d['totalVolumeMl'])), ('Collected', day(d['collectionDate']))]),
        gap,
        Text('Processing progress', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        StatusTimeline([
          const TimelineStep('Collected', done: true),
          TimelineStep('Received at the milk bank', done: received && d['collectionStatus'] == 'Received', current: !received,
              failed: d['collectionStatus'] == 'Cancelled'),
          TimelineStep('Screening ${d['screeningStatus'] == 'Pending' ? '' : statusLabel('${d['screeningStatus']}').toLowerCase()}'.trim(),
              done: d['screeningStatus'] == 'Cleared', failed: d['screeningStatus'] == 'Failed', current: received && !screened),
        ]),
        if (bags.isNotEmpty) ...[
          gap,
          Text('Bags', style: Theme.of(context).textTheme.titleSmall),
          for (final b in bags)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.water_drop_outlined, size: 20),
              title: Text('${b['bagCode']}'),
              subtitle: Text(day(b['collectionDate'])),
              trailing: Text(ml(b['volumeMl'])),
            ),
        ],
      ]),
    );
  }
}
