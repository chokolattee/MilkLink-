import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/local_fetch.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';

/// Still being received or screened (the rest are in Donation History).
bool donationInProgress(Map<String, dynamic> d) =>
    d['collectionStatus'] == 'Recorded' || (d['collectionStatus'] == 'Received' && d['screeningStatus'] == 'Pending');

// ============================================================ home

class DonorHome extends StatelessWidget {
  const DonorHome({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return MobileAsync<List<dynamic>>(
      load: () => Future.wait([
        api.get('/dashboard').then((r) => mapOf(r.data)),
        optionalList(api.get('/donations/mine')),
        optionalList(api.get('/donor-applications/mine')),
      ]),
      builder: (context, data, reload) {
        final d = data[0] as Map<String, dynamic>;
        final donations = data[1] as List<Map<String, dynamic>>;
        final apps = data[2] as List<Map<String, dynamic>>;
        final donor = mapOf(d['donor']);
        final totals = mapOf(d['donations']);
        final app = apps.isEmpty ? null : apps.first;
        final upcoming = asMaps(d['upcomingPickups']);
        final eligibility = '${donor['eligibilityStatus'] ?? 'Pending'}';
        return [
          Inset(Text('Hello, ${auth.user!.fullName}', style: Theme.of(context).textTheme.titleLarge)),
          if (donor.isNotEmpty) Inset(Text('Donor ${donor['donorCode']}', style: Theme.of(context).textTheme.bodySmall)),
          if (donor.isEmpty) const Inset(InfoBanner('No donor record is linked to this account yet. Contact the Human Milk Bank.')),
          StatusCard(
            title: 'Eligibility',
            status: eligibility,
            icon: Icons.verified_outlined,
            message: eligibility == 'Eligible'
                ? 'You may donate. Request a pickup when you have milk ready.'
                : 'Eligibility is decided by Human Milk Bank staff after screening.',
            action: 'Eligibility and screening',
            onAction: () => milkLinkGo(context, Modules.screening.path),
          ),
          if (app != null)
            StatusCard(
              title: 'Application ${app['referenceNumber'] ?? ''}',
              status: '${app['status']}',
              icon: Icons.description_outlined,
              message: 'Submitted ${day(app['submittedAt'])}.',
              action: 'View my application',
              onAction: () => milkLinkGo(context, Modules.myApplication.path),
            ),
          FigureGrid(tiles: [
            FigureTile(label: 'Total donated', value: ml(totals['volumeMl'] ?? 0), icon: Icons.water_drop_outlined,
                onTap: () => milkLinkGo(context, Modules.donationHistory.path)),
            FigureTile(label: 'Donations', value: '${totals['count'] ?? 0}', icon: Icons.inventory_2_outlined,
                onTap: () => milkLinkGo(context, Modules.donationHistory.path)),
            FigureTile(label: 'Last collection', value: day(totals['lastCollectionDate']), icon: Icons.event_available_outlined),
            FigureTile(label: 'Upcoming pickups', value: '${upcoming.length}', icon: Icons.local_shipping_outlined,
                onTap: () => milkLinkGo(context, Modules.mySchedule.path)),
          ]),
          SectionCard(
            title: 'Upcoming pickups',
            trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.mySchedule.path), child: const Text('Schedule')),
            child: upcoming.isEmpty
                ? const Text('No upcoming pickup is scheduled.')
                : Column(children: [
                    for (final s in upcoming)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.local_shipping_outlined),
                        title: Text(when(s['pickupAt'])),
                        subtitle: Text('${s['scheduleCode']}'),
                        trailing: StatusBadge('${s['status']}'),
                      ),
                  ]),
          ),
          SectionCard(
            title: 'Recent donations',
            trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.donationHistory.path), child: const Text('History')),
            child: donations.isEmpty
                ? const Text('No donations recorded yet.')
                : Column(children: [
                    for (final x in donations.take(3))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${x['donationCode']} Â· ${ml(x['totalVolumeMl'])}'),
                        subtitle: Text('${day(x['collectionDate'])} Â· ${x['bagCount'] ?? 0} bags'),
                        trailing: StatusBadge('${x['screeningStatus']}'),
                        onTap: () => showDonationSheet(context, x),
                      ),
                  ]),
          ),
        ];
      },
    );
  }
}

// ============================================================ donations

/// My Donations ([history] false: only those still being processed) or Donation History.
class MyDonationsMobile extends StatefulWidget {
  const MyDonationsMobile({super.key, required this.auth, this.history = false});
  final AuthController auth;
  final bool history;

  @override
  State<MyDonationsMobile> createState() => _MyDonationsMobileState();
}

class _MyDonationsMobileState extends State<MyDonationsMobile> {
  late final MobileListQuery _q = MobileListQuery(
    fetch: localFetch(
      () async => (await widget.auth.api.get('/donations/mine')).data,
      searchKeys: const ['donationCode', 'collectionOutpost'],
      keep: widget.history ? null : donationInProgress,
    ),
    sortKey: 'collectionDate',
  );

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      searchHint: 'Reference or outpost',
      emptyMessage: widget.history ? 'No donations recorded yet.' : 'No donations are being processed right now.',
      header: [
        if (!widget.history)
          const Inset(Text('Donations still being received or screened. Completed ones move to Donation History.')),
      ],
      filters: const [
        MobileFilter('collectionStatus', 'Collection', ['Recorded', 'Received', 'Cancelled']),
        MobileFilter('screeningStatus', 'Screening', ['Pending', 'Cleared', 'Failed']),
      ],
      sorts: const [
        MobileSort('collectionDate', 'Newest first'),
        MobileSort('collectionDate', 'Oldest first', ascending: true),
        MobileSort('totalVolumeMl', 'Largest volume'),
      ],
      itemBuilder: (context, r) => RecordCard(
        title: '${r['donationCode']}',
        status: '${r['screeningStatus']}',
        lines: [
          (Icons.event, day(r['collectionDate'])),
          (Icons.water_drop_outlined, '${r['bagCount'] ?? 0} bags Â· ${ml(r['totalVolumeMl'])}'),
          (Icons.inventory_2_outlined, 'Collection: ${statusLabel('${r['collectionStatus']}')}'),
        ],
        onTap: () => showDonationSheet(context, r),
      ),
    );
  }
}

/// Processing steps of one donation.
List<TimelineStep> donationTimeline(Map<String, dynamic> d) {
  final collection = '${d['collectionStatus']}';
  final screening = '${d['screeningStatus']}';
  final received = collection == 'Received' || collection == 'Cancelled';
  return [
    const TimelineStep('Collected', done: true),
    TimelineStep('Received at the milk bank', done: collection == 'Received', current: !received, failed: collection == 'Cancelled'),
    TimelineStep(screening == 'Pending' ? 'Screening' : 'Screening ${statusLabel(screening).toLowerCase()}',
        done: screening == 'Cleared', failed: screening == 'Failed', current: received && collection != 'Cancelled' && screening == 'Pending'),
  ];
}

/// Donation detail as a bottom sheet: figures, progress and bags.
Future<void> showDonationSheet(BuildContext context, Map<String, dynamic> d) {
  final bags = asMaps(d['bags']);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, controller) => ListView(controller: controller, padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
        Row(children: [
          Expanded(child: Text('Donation ${d['donationCode']}', style: Theme.of(ctx).textTheme.titleLarge)),
          StatusBadge('${d['collectionStatus']}'),
        ]),
        const SizedBox(height: 12),
        FactList([
          ('Collected', day(d['collectionDate'])),
          ('Bags', '${d['bagCount'] ?? 0}'),
          ('Total volume', ml(d['totalVolumeMl'])),
          ('Outpost', d['collectionOutpost']?.toString()),
        ]),
        Text('Processing progress', style: Theme.of(ctx).textTheme.titleMedium),
        const SizedBox(height: 12),
        ProgressTimeline(donationTimeline(d)),
        if (bags.isNotEmpty) ...[
          Text('Bags', style: Theme.of(ctx).textTheme.titleMedium),
          for (final b in bags)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.water_drop_outlined),
              title: Text('${b['bagCode']}'),
              subtitle: Text(day(b['collectionDate'])),
              trailing: Text(ml(b['volumeMl'])),
            ),
        ],
      ]),
    ),
  );
}

// ============================================================ schedule

class MyScheduleMobile extends StatefulWidget {
  const MyScheduleMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MyScheduleMobile> createState() => _MyScheduleMobileState();
}

class _MyScheduleMobileState extends State<MyScheduleMobile> {
  late final MobileListQuery _q = MobileListQuery(
    fetch: localFetch(
      () async => (await _api.get('/schedules/mine')).data,
      searchKeys: const ['scheduleCode', 'pickupAddress', 'outpost'],
    ),
    sortKey: 'pickupAt',
  );

  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _request() async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _PickupRequestSheet(),
    );
    if (body == null || !mounted) return;
    final key = body.remove('_key') as String;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _api.post('/schedules', body: body, headers: {'Idempotency-Key': key});
      messenger.showSnackBar(const SnackBar(content: Text('Pickup requested. The Human Milk Bank will confirm the schedule.')));
      await _q.refresh();
    } on ApiException catch (e) {
      // Offline: keep the request on the device; the queue sends it with the same Idempotency-Key.
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null) {
        await queue.enqueue(id: key, label: 'Pickup request for ${when(body['pickupAt'])}', path: '/schedules', body: body);
        messenger.showSnackBar(const SnackBar(content: Text('No connection. The request is saved on this device and will be sent automatically.')));
        return;
      }
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  Future<void> _actions(Map<String, dynamic> r) async {
    final choice = await showActionSheet<String>(context, title: '${r['scheduleCode']}', actions: const [
      SheetAction('reschedule', 'Reschedule', Icons.edit_calendar_outlined),
      SheetAction('cancel', 'Cancel pickup', Icons.event_busy_outlined, destructive: true),
    ]);
    if (!mounted || choice == null) return;
    if (choice == 'reschedule') {
      final at = await pickFutureDateTime(context, initial: parseDate(r['pickupAt']));
      if (at == null || !mounted) return;
      final reason = await showReasonSheet(context, title: 'Reschedule pickup', message: 'New time: ${formatDateTime(at)}', confirm: 'Reschedule');
      if (reason == null || !mounted) return;
      await runAction(context, () => _api.post('/schedules/${r['_id']}/reschedule', body: {'pickupAt': at.toUtc().toIso8601String(), 'reason': reason}),
          'Pickup rescheduled.', reload: _q.refresh);
    } else {
      final reason = await showReasonSheet(context,
          title: 'Cancel pickup ${r['scheduleCode']}?', message: 'Staff are notified.', confirm: 'Cancel pickup', destructive: true);
      if (reason == null || !mounted) return;
      await runAction(context, () => _api.post('/schedules/${r['_id']}/cancel', body: {'reason': reason}), 'Pickup cancelled.', reload: _q.refresh);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      floatingActionButton: FloatingActionButton.extended(onPressed: _request, icon: const Icon(Icons.add), label: const Text('Request pickup')),
      body: RecordList(
        query: _q,
        searchHint: 'Reference or address',
        emptyMessage: 'No pickups yet. Request one when you have milk ready.',
        filters: const [
          MobileFilter('status', 'Status', ['Requested', 'Scheduled', 'Assigned', 'Rescheduled', 'Collected', 'Cancelled', 'Missed']),
        ],
        sorts: const [MobileSort('pickupAt', 'Latest first'), MobileSort('pickupAt', 'Earliest first', ascending: true)],
        itemBuilder: (context, r) {
          final open = openScheduleStatuses.contains(r['status']);
          final collector = mapOf(r['assignedPersonnel'])['fullName'];
          return RecordCard(
            title: when(r['pickupAt']),
            subtitle: '${r['scheduleCode']}',
            status: '${r['status']}',
            lines: [
              (Icons.place_outlined, '${r['pickupAddress'] ?? ''}'),
              if (collector != null) (Icons.person_outline, 'Collector: $collector'),
            ],
            onActions: open ? () => _actions(r) : null,
          );
        },
      ),
    );
  }
}

class _PickupRequestSheet extends StatefulWidget {
  const _PickupRequestSheet();

  @override
  State<_PickupRequestSheet> createState() => _PickupRequestSheetState();
}

class _PickupRequestSheetState extends State<_PickupRequestSheet> {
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text('Request a milk pickup', style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              style: wideOutlined,
              icon: const Icon(Icons.schedule),
              label: Text(_at == null ? 'Choose pickup date and time *' : formatDateTime(_at)),
              onPressed: () async {
                final at = await pickFutureDateTime(context, initial: _at);
                if (at != null) setState(() => _at = at);
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _address,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Pickup address', helperText: 'Leave blank to use your address on record.'),
            ),
            TextField(controller: _contact, maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person (optional)')),
            TextField(controller: _notes, maxLength: 2000, maxLines: 3, minLines: 1, decoration: const InputDecoration(labelText: 'Notes (optional)')),
            const SizedBox(height: 8),
            FilledButton(
              style: wideButton,
              onPressed: _at == null
                  ? null
                  : () => Navigator.pop(context, <String, dynamic>{
                        '_key': _key,
                        'pickupAt': _at!.toUtc().toIso8601String(),
                        if (_address.text.trim().isNotEmpty) 'pickupAddress': _address.text.trim(),
                        if (_contact.text.trim().isNotEmpty) 'contactPerson': _contact.text.trim(),
                        if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
                      }),
              child: const Text('Request pickup'),
            ),
          ]),
        ),
      ),
    );
  }
}

// ============================================================ eligibility and screening

class ScreeningMobile extends StatelessWidget {
  const ScreeningMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return MobileAsync<List<dynamic>>(
      load: () => Future.wait([
        auth.api.get('/donors/me').then((r) => mapOf(r.data)),
        auth.api.get('/donor-applications/mine').then((r) => asMaps(r.data)),
      ]),
      builder: (context, data, _) {
        final donor = data[0] as Map<String, dynamic>;
        final apps = data[1] as List<Map<String, dynamic>>;
        final results = apps.isEmpty ? const <Map<String, dynamic>>[] : asMaps(apps.first['screeningResults']);
        return [
          StatusCard(
            title: 'Eligibility',
            status: '${donor['eligibilityStatus'] ?? 'Pending'}',
            icon: Icons.verified_outlined,
            message: 'Decisions are made by Human Milk Bank staff. Contact them if you have questions.',
          ),
          SectionCard(
            title: 'Record',
            child: FactList([
              ('Donor code', donor['donorCode']?.toString()),
              ('Verification', donor['verificationStatus']?.toString()),
              ('Application', apps.isEmpty ? null : statusLabel('${apps.first['status']}')),
            ]),
          ),
          SectionCard(
            title: 'Screening results',
            child: results.isEmpty
                ? const Text('No screening results have been recorded yet.')
                : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    const Text('Results are recorded exactly as the laboratory reported them.', style: TextStyle(fontSize: 12)),
                    for (final r in results)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.science_outlined),
                        title: Text('${r['test']}'),
                        subtitle: Text([day(r['date']), if (r['notes'] != null) '${r['notes']}'].join(' Â· ')),
                        trailing: StatusBadge('${r['result']}'),
                      ),
                  ]),
          ),
        ];
      },
    );
  }
}
