import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/records.dart';

/// Website dashboard. One page per portal, all built from real records:
/// `GET /dashboard` plus the user's own lists where the dashboard needs rows.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    switch (portalOf(auth.user!)) {
      case Portal.donor:
        return _DonorDashboard(auth: auth);
      case Portal.recipient:
        return _RecipientDashboard(auth: auth);
      case Portal.admin:
        return _AdminDashboard(auth: auth);
      case Portal.staff:
      case Portal.specializedStaff:
        return _StaffDashboard(auth: auth);
    }
  }
}

void _go(BuildContext context, String path) => milkLinkGo(context, path);

Future<List<Map<String, dynamic>>> _optional(Future<ApiResult> call) async {
  try {
    return asMaps((await call).data);
  } catch (_) {
    return const []; // a side list never blocks the dashboard
  }
}

String _greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
}

// ---------------------------------------------------------------- shared panels

class _NewsPanel extends StatelessWidget {
  const _NewsPanel(this.news);
  final Map<String, dynamic> news;

  @override
  Widget build(BuildContext context) {
    final ann = asMaps(news['announcements']);
    final events = asMaps(news['events']);
    return Panel(
      title: 'Announcements and events',
      trailing: TextButton(onPressed: () => _go(context, Modules.news.path), child: const Text('View all')),
      child: ann.isEmpty && events.isEmpty
          ? const Text('Nothing published right now.')
          : Column(children: [
              for (final a in ann)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.campaign_outlined),
                  title: Text('${a['title']}'),
                  subtitle: Text(day(a['publicationDate'])),
                  onTap: () => _go(context, Modules.news.path),
                ),
              for (final e in events)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.event_outlined),
                  title: Text('${e['title']}'),
                  subtitle: Text([day(e['date']), if (e['time'] != null) '${e['time']}', if (e['venue'] != null) '${e['venue']}'].join(' Â· ')),
                  onTap: () => _go(context, Modules.news.path),
                ),
            ]),
    );
  }
}

class _NotificationsPanel extends StatelessWidget {
  const _NotificationsPanel(this.items);
  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    return Panel(
      title: 'Recent notifications',
      trailing: TextButton(onPressed: () => _go(context, Modules.notifications.path), child: const Text('View all')),
      child: items.isEmpty
          ? const Text('No notifications.')
          : Column(children: [
              for (final n in items)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(n['readAt'] == null ? Icons.circle : Icons.circle_outlined, size: 12, color: MilkLinkColors.primary),
                  title: Text('${n['title'] ?? ''}', style: n['readAt'] == null ? const TextStyle(fontWeight: FontWeight.w600) : null),
                  subtitle: Text('${n['body'] ?? ''}\n${when(n['createdAt'])}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  isThreeLine: true,
                ),
            ]),
    );
  }
}

class _MiniTable extends StatelessWidget {
  const _MiniTable({required this.headers, required this.rows, this.numeric = const {}});
  final List<String> headers;
  final List<List<Widget>> rows;
  final Set<int> numeric;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelLarge;
    Widget cell(int i, Widget child) => Expanded(
        child: Align(alignment: numeric.contains(i) ? Alignment.centerRight : Alignment.centerLeft, child: child));
    return Column(children: [
      Container(
        color: MilkLinkColors.paleBlue.withValues(alpha: 0.6),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        child: Row(children: [for (var i = 0; i < headers.length; i++) cell(i, Text(headers[i], style: style))]),
      ),
      for (final row in rows)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: MilkLinkColors.paleBlue))),
          child: Row(children: [for (var i = 0; i < row.length; i++) cell(i, row[i])]),
        ),
    ]);
  }
}

// ---------------------------------------------------------------- donor

class _DonorDashboard extends StatelessWidget {
  const _DonorDashboard({required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait([
        api.get('/dashboard').then((r) => mapOf(r.data)),
        _optional(api.get('/donations/mine')),
        _optional(api.get('/notifications', query: {'limit': '5'})),
        _optional(api.get('/donor-applications/mine')),
      ]),
      builder: (context, data, reload) {
        final d = data[0] as Map<String, dynamic>;
        final donations = data[1] as List<Map<String, dynamic>>;
        final notes = data[2] as List<Map<String, dynamic>>;
        final apps = data[3] as List<Map<String, dynamic>>;
        final donor = mapOf(d['donor']);
        final totals = mapOf(d['donations']);
        final app = apps.isEmpty ? null : apps.first;
        final upcoming = asMaps(d['upcomingPickups']);
        return PortalPage(
          title: '${_greeting()}, ${auth.user!.fullName}',
          subtitle: donor.isEmpty ? 'Donor portal' : 'Donor portal Â· ${donor['donorCode']}',
          actions: [OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh'))],
          children: [
            if (donor.isEmpty) const InfoBanner('No donor record is linked to this account yet. Contact the Human Milk Bank.'),
            KpiGrid(cards: [
              KpiCard(label: 'Application', value: app == null ? 'â€”' : statusLabel('${app['status']}'), icon: Icons.description_outlined,
                  tone: app == null ? StatusTone.neutral : statusTone('${app['status']}'), onTap: () => _go(context, Modules.myApplication.path)),
              KpiCard(label: 'Eligibility', value: statusLabel('${donor['eligibilityStatus'] ?? 'â€”'}'), icon: Icons.verified_outlined,
                  tone: statusTone('${donor['eligibilityStatus']}'), onTap: () => _go(context, Modules.screening.path)),
              KpiCard(label: 'Total donated', value: ml(totals['volumeMl'] ?? 0), icon: Icons.water_drop_outlined,
                  caption: '${totals['count'] ?? 0} donations', onTap: () => _go(context, Modules.donationHistory.path)),
              KpiCard(label: 'Last collection', value: day(totals['lastCollectionDate']), icon: Icons.event_available_outlined),
            ]),
            gap,
            PanelRow(children: [
              Panel(
                title: 'Application and screening',
                trailing: TextButton(onPressed: () => _go(context, Modules.screening.path), child: const Text('Details')),
                child: FieldList([
                  ('Reference number', app?['referenceNumber']?.toString()),
                  ('Application status', app == null ? null : statusLabel('${app['status']}')),
                  ('Verification', donor['verificationStatus']?.toString()),
                  ('Eligibility', donor['eligibilityStatus'] == null ? null : statusLabel('${donor['eligibilityStatus']}')),
                  ('Screening results recorded', app == null ? null : '${asMaps(app['screeningResults']).length}'),
                  ('Submitted', app == null ? null : day(app['submittedAt'])),
                ], minColumnWidth: 200),
              ),
              Panel(
                title: 'Upcoming donation schedule',
                trailing: TextButton(onPressed: () => _go(context, Modules.mySchedule.path), child: const Text('Schedule')),
                child: upcoming.isEmpty
                    ? const Text('No upcoming pickup is scheduled.')
                    : Column(children: [
                        for (final s in upcoming)
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.local_shipping_outlined),
                            title: Text(when(s['pickupAt'])),
                            subtitle: Text('${s['scheduleCode']}'),
                            trailing: StatusBadge('${s['status']}'),
                          ),
                      ]),
              ),
            ]),
            gap,
            Panel(
              title: 'Recent donations',
              trailing: TextButton(onPressed: () => _go(context, Modules.donationHistory.path), child: const Text('Full history')),
              child: donations.isEmpty
                  ? const Text('No donations recorded yet.')
                  : _MiniTable(
                      headers: const ['Reference', 'Collection date', 'Bags', 'Volume', 'Collection', 'Screening'],
                      numeric: const {2, 3},
                      rows: [
                        for (final x in donations.take(5))
                          [
                            Text('${x['donationCode']}'),
                            Text(day(x['collectionDate'])),
                            Text('${x['bagCount'] ?? 0}'),
                            Text(ml(x['totalVolumeMl'])),
                            StatusBadge('${x['collectionStatus']}'),
                            StatusBadge('${x['screeningStatus']}'),
                          ],
                      ],
                    ),
            ),
            gap,
            PanelRow(children: [_NewsPanel(mapOf(d['news'])), _NotificationsPanel(notes)]),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- recipient

class _RecipientDashboard extends StatelessWidget {
  const _RecipientDashboard({required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait([
        api.get('/dashboard').then((r) => mapOf(r.data)),
        api.get('/recipients/me').then((r) => mapOf(r.data)).catchError((_) => <String, dynamic>{}),
        _optional(api.get('/requests/mine')),
        _optional(api.get('/notifications', query: {'limit': '5'})),
      ]),
      builder: (context, data, reload) {
        final d = data[0] as Map<String, dynamic>;
        final rec = data[1] as Map<String, dynamic>;
        final requests = data[2] as List<Map<String, dynamic>>;
        final notes = data[3] as List<Map<String, dynamic>>;
        final g = mapOf(rec['guardian']);
        final child = mapOf(rec['child']);
        final a = mapOf(rec['assessment']);
        final active = requests.where((r) => !closedRequestStatuses.contains(r['status'])).firstOrNull;
        return PortalPage(
          title: '${_greeting()}, ${auth.user!.fullName}',
          subtitle: rec.isEmpty ? 'Recipient portal' : 'Recipient portal Â· ${rec['recipientCode']}',
          actions: [
            OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
            FilledButton.icon(
              onPressed: active != null || rec['status'] != 'Active' ? null : () => _go(context, Modules.requestMilk.path),
              icon: const Icon(Icons.add),
              label: const Text('Request donor milk'),
            ),
          ],
          children: [
            if (rec.isEmpty) const InfoBanner('No recipient record is linked to this account yet. Contact the Human Milk Bank.'),
            if (rec.isNotEmpty && rec['status'] != 'Active')
              InfoBanner('Your registration is ${statusLabel('${rec['status']}').toLowerCase()}. You can request milk once it is active.'),
            KpiGrid(cards: [
              KpiCard(label: 'Registration', value: statusLabel('${rec['status'] ?? 'â€”'}'), icon: Icons.how_to_reg_outlined,
                  tone: statusTone('${rec['status']}'), onTap: () => _go(context, Modules.myApplication.path)),
              KpiCard(label: 'Assessed quantity', value: a.isEmpty ? 'â€”' : ml(a['assessedQuantityMl']), icon: Icons.assignment_turned_in_outlined,
                  caption: a.isEmpty ? 'No assessment yet' : 'Until ${day(a['periodEnd'])}', onTap: () => _go(context, Modules.assessment.path)),
              KpiCard(label: 'Requested (active)', value: active == null ? 'â€”' : ml(active['requestedQuantityMl']), icon: Icons.local_drink_outlined),
              KpiCard(label: 'Approved (active)', value: active?['approvedQuantityMl'] == null ? 'â€”' : ml(active!['approvedQuantityMl']),
                  icon: Icons.check_circle_outline, tone: StatusTone.success),
            ]),
            gap,
            PanelRow(children: [
              Panel(
                title: 'Parent / guardian',
                child: FieldList([
                  ('Name', [g['firstName'], g['middleName'], g['lastName']].where((x) => x != null && '$x'.isNotEmpty).join(' ')),
                  ('Relationship', g['relationship']?.toString()),
                  ('Contact number', g['contactNumber']?.toString()),
                  ('Email', g['email']?.toString() ?? 'Not provided'),
                ], minColumnWidth: 200),
              ),
              Panel(
                title: 'Child',
                trailing: TextButton(onPressed: () => _go(context, Modules.childInfo.path), child: const Text('Details')),
                child: FieldList([
                  ('Name', child['name']?.toString()),
                  ('Date of birth', day(child['dateOfBirth'])),
                  ('Sex', child['sex']?.toString()),
                  ('Gestation at birth', child['gestationWeeks'] == null ? null : '${child['gestationWeeks']} weeks'),
                ], minColumnWidth: 200),
              ),
            ]),
            gap,
            PanelRow(flex: const [3, 2], children: [
              Panel(
                title: active == null ? 'Active milk request' : 'Active request ${active['requestNumber']}',
                trailing: active == null ? null : TextButton(onPressed: () => _go(context, '/app/requests/${active['_id']}'), child: const Text('Open')),
                child: active == null
                    ? const Text('You have no open milk request.')
                    : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        StatLine([
                          ('Type', '${active['requestType']}'),
                          ('Requested', ml(active['requestedQuantityMl'])),
                          ('Approved', ml(active['approvedQuantityMl'])),
                          ('Willing to wait', active['willingToWait'] == true ? 'Yes' : 'No'),
                        ]),
                        if (active['status'] == 'WaitingForMilkAvailability')
                          const InfoBanner('Your request is approved and waiting for milk to become available. You will be notified.'),
                        gap,
                        StatusTimeline(requestTimeline(active)),
                      ]),
              ),
              Panel(
                title: 'Recent requests',
                trailing: TextButton(onPressed: () => _go(context, Modules.myRequestHistory.path), child: const Text('History')),
                child: requests.isEmpty
                    ? const Text('No requests yet.')
                    : Column(children: [
                        for (final r in requests.take(5))
                          ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text('${r['requestNumber']} Â· ${ml(r['requestedQuantityMl'])}'),
                            subtitle: Text('${r['requestType']} Â· ${day(r['requestDate'])}'),
                            trailing: StatusBadge(requestLabel(r['status'])),
                            onTap: () => _go(context, '/app/requests/${r['_id']}'),
                          ),
                      ]),
              ),
            ]),
            gap,
            PanelRow(children: [_NewsPanel(mapOf(d['news'])), _NotificationsPanel(notes)]),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- staff

/// Work-queue labels, icons and the page each opens on the website.
const _queues = <String, (String, IconData, String)>{
  'donorApplications': ('Donor applications to review', Icons.volunteer_activism_outlined, '/app/applications/donor'),
  'recipientApplications': ('Pending recipient applications', Icons.child_care_outlined, '/app/applications/recipient'),
  'registeredRecipients': ('Registered recipients', Icons.family_restroom_outlined, '/app/recipients'),
  'requestsToReview': ('Pending milk requests', Icons.assignment_late_outlined, '/app/requests?status=Submitted'),
  'requestsUnderReview': ('Requests under review', Icons.rate_review_outlined, '/app/requests?status=UnderReview'),
  'requestsApproved': ('Approved requests', Icons.check_circle_outline, '/app/requests?status=Approved'),
  'requestsWaitingForMilk': ('Waiting for milk', Icons.hourglass_bottom, '/app/requests?status=WaitingForMilkAvailability'),
  'readyForRelease': ('Ready for release', Icons.outbox_outlined, '/app/dispensing?status=ReadyForRelease'),
  'outForPickupOrDelivery': ('Out for pickup or delivery', Icons.local_shipping_outlined, '/app/dispensing?status=ForPickupOrDelivery'),
  'requestsCompleted': ('Completed requests', Icons.task_alt, '/app/request-history?status=Completed'),
  'requestsToAllocate': ('Requests to allocate', Icons.playlist_add_check, '/app/requests?status=Approved'),
  'requestsToPrepare': ('Requests to prepare', Icons.inventory_outlined, '/app/requests?status=ForPreparation'),
  'myDeliveries': ('My deliveries', Icons.delivery_dining_outlined, '/app/deliveries'),
  'pickupRequests': ('Pickup requests to confirm', Icons.event_note_outlined, '/app/schedules'),
  'pickupsToday': ('Pickups today', Icons.today_outlined, '/app/schedules'),
  'myPickupsToday': ('My pickups today', Icons.person_pin_circle_outlined, '/app/schedules'),
  'donationsToReceive': ('Donations to receive', Icons.move_to_inbox_outlined, '/app/donations'),
  'pendingTransfers': ('Transfers to confirm', Icons.swap_horiz, '/app/transfers'),
  'screeningPending': ('Awaiting screening decision', Icons.fact_check_outlined, '/app/donations'),
  'labTestsWaiting': ('Batches awaiting lab tests', Icons.biotech_outlined, '/app/laboratory'),
  'bagsAwaitingPasteurization': ('Bags awaiting pasteurization', Icons.local_fire_department_outlined, '/app/batches/new'),
  'batchesInProcess': ('Batches in process', Icons.science_outlined, '/app/pasteurization'),
  'bottlesExpiringIn7Days': ('Bottles expiring within 7 days', Icons.warning_amber, '/app/storage'),
};

List<Widget> _queueCards(BuildContext context, Map<String, dynamic> queues) => [
      for (final e in queues.entries)
        if (_queues.containsKey(e.key))
          KpiCard(
            label: _queues[e.key]!.$1,
            value: '${e.value}',
            icon: _queues[e.key]!.$2,
            tone: (e.value as num? ?? 0) > 0 ? StatusTone.warning : StatusTone.success,
            onTap: () => _go(context, _queues[e.key]!.$3),
          ),
    ];

Widget _quantities(Map<String, dynamic> q) => Panel(
      title: 'Requested, approved and dispensed',
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        BarCompare(bars: [
          ('Requested', q['requestedMl'] ?? 0, MilkLinkColors.secondary),
          ('Approved', q['approvedMl'] ?? 0, MilkLinkColors.primary),
          ('Dispensed', q['dispensedMl'] ?? 0, MilkLinkColors.success),
        ], unit: ' mL'),
        const SizedBox(height: 6),
        const Text('Totals over all requests that were not rejected or cancelled.', style: TextStyle(fontSize: 12)),
      ]),
    );

Widget _activity(String title, List<Map<String, dynamic>> items, {bool showActor = false}) => Panel(
      title: title,
      child: items.isEmpty
          ? const Text('No recent activity.')
          : Column(children: [
              for (final a in items)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.history, size: 20),
                  title: Text(statusLabel('${a['action']}'.replaceAll('_', ' ').replaceAll('.', ' Â· '))),
                  subtitle: Text([
                    when(a['createdAt']),
                    if (showActor && a['actor'] is Map) '${a['actor']['fullName']} (${a['actor']['role']})',
                    if (a['entityType'] != null) '${a['entityType']}',
                  ].join(' Â· ')),
                ),
            ]),
    );

Widget _stock(List<Map<String, dynamic>> stock) => Panel(
      title: 'Milk stock by status',
      child: stock.isEmpty
          ? const Text('No milk in stock.')
          : _MiniTable(
              headers: const ['Unit', 'Status', 'Count', 'Volume'],
              numeric: const {2, 3},
              rows: [
                for (final s in stock)
                  [
                    Text(s['unitType'] == 'Bottle' ? 'Bottles' : 'Bags'),
                    StatusBadge('${s['status']}'),
                    Text('${s['count']}'),
                    Text(ml(s['volumeMl'])),
                  ],
              ],
            ),
    );

class _StaffDashboard extends StatelessWidget {
  const _StaffDashboard({required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/dashboard')).data),
      builder: (context, d, reload) {
        final queues = mapOf(d['queues']);
        final specs = ((d['specializations'] as List?) ?? const []).map((e) => permissionLabels['$e'] ?? '$e').join(', ');
        final q = d['requestQuantities'] is Map ? mapOf(d['requestQuantities']) : null;
        final stock = asMaps(d['stock']);
        return PortalPage(
          title: '${_greeting()}, ${auth.user!.fullName}',
          subtitle: specs.isEmpty ? 'Staff portal' : 'Staff portal Â· $specs',
          actions: [OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh'))],
          children: [
            if (queues.isEmpty) const InfoBanner('No work queues match your permissions. Ask an administrator if this is unexpected.'),
            KpiGrid(cards: _queueCards(context, queues)),
            gap,
            if (q != null || stock.isNotEmpty) ...[
              PanelRow(children: [if (q != null) _quantities(q), if (stock.isNotEmpty) _stock(stock)]),
              gap,
            ],
            PanelRow(children: [
              _activity('My recent activity', asMaps(d['myActivity'])),
              _NewsPanel(mapOf(d['news'])),
            ]),
          ],
        );
      },
    );
  }
}

// ---------------------------------------------------------------- admin

class _AdminDashboard extends StatelessWidget {
  const _AdminDashboard({required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return AsyncBody<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/dashboard')).data),
      builder: (context, d, reload) {
        final a = mapOf(d['admin']);
        final t = mapOf(a['totals']);
        final users = mapOf(a['usersByStatus']);
        final units = asMaps(a['inventoryByUnit']);
        final outposts = asMaps(a['outpostCollections']);
        final deliveries = asMaps(a['inpatientDeliveries']);
        final upcoming = asMaps(a['upcomingSchedules']);
        final byStatus = mapOf(a['requestsByStatus']);
        KpiCard k(String label, Object? v, IconData icon, String path, {StatusTone tone = StatusTone.info, String? caption}) =>
            KpiCard(label: label, value: '${v ?? 0}', icon: icon, tone: tone, caption: caption, onTap: () => _go(context, path));
        return PortalPage(
          title: 'Administration dashboard',
          subtitle: 'Pasig City Human Milk Bank Â· live figures from MilkLink records',
          actions: [
            OutlinedButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
            FilledButton.icon(onPressed: () => _go(context, Modules.reports.path), icon: const Icon(Icons.bar_chart), label: const Text('Reports')),
          ],
          children: [
            Text('Donors and recipients', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            KpiGrid(cards: [
              k('Total donors', t['donors'], Icons.volunteer_activism_outlined, Modules.donors.path),
              k('Pending donor applications', t['pendingDonorApplications'], Icons.pending_actions, '/app/applications/donor',
                  tone: StatusTone.warning),
              k('Eligible donors', t['eligibleDonors'], Icons.verified_outlined, '${Modules.donors.path}?eligibilityStatus=Eligible',
                  tone: StatusTone.success),
              k('Registered recipients', t['registeredRecipients'], Icons.family_restroom_outlined, Modules.recipients.path),
              k('Pending recipient applications', t['pendingRecipientApplications'], Icons.pending_actions, '/app/applications/recipient',
                  tone: StatusTone.warning),
              k('Accounts awaiting activation', users['PendingActivation'], Icons.hourglass_empty, Modules.users.path,
                  tone: StatusTone.warning),
            ]),
            gap,
            Text('Milk operations', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            KpiGrid(cards: [
              k('Total donations', t['donations'], Icons.inventory_2_outlined, Modules.donations.path),
              KpiCard(label: 'Total collected volume', value: ml(t['collectedVolumeMl'] ?? 0), icon: Icons.water_drop_outlined),
              k('Pending screening', t['pendingScreening'], Icons.fact_check_outlined, Modules.donations.path, tone: StatusTone.warning),
              k('Bags pending processing', t['pendingProcessing'], Icons.hourglass_top, Modules.pasteurization.path, tone: StatusTone.warning),
              k('Active batches', t['activeBatches'], Icons.science_outlined, Modules.batches.path),
              KpiCard(
                  label: 'Available milk', value: ml(t['availableVolumeMl'] ?? 0), icon: Icons.local_drink_outlined,
                  tone: StatusTone.success, caption: '${t['availableBottles'] ?? 0} released bottles, unallocated volume'),
            ]),
            gap,
            Text('Requests and distribution', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            KpiGrid(cards: [
              k('Pending requests', t['pendingRequests'], Icons.assignment_late_outlined, Modules.requests.path, tone: StatusTone.warning),
              k('Approved requests', t['approvedRequests'], Icons.check_circle_outline, '${Modules.requests.path}?status=Approved'),
              k('Waiting for milk', byStatus['WaitingForMilkAvailability'], Icons.hourglass_bottom,
                  '${Modules.requests.path}?status=WaitingForMilkAvailability', tone: StatusTone.warning),
              k('Completed distributions', t['completedDistributions'], Icons.task_alt, '${Modules.requestHistory.path}?status=Completed',
                  tone: StatusTone.success),
            ]),
            gap,
            PanelRow(children: [_quantities(mapOf(a['requestQuantities'])), _requestStatusPanel(byStatus)]),
            gap,
            Panel(
              title: 'Inventory by facility and storage unit',
              trailing: TextButton(onPressed: () => _go(context, Modules.storageUnits.path), child: const Text('Storage facilities')),
              child: units.isEmpty
                  ? const Text('No milk is currently held.')
                  : _MiniTable(
                      headers: const ['Facility', 'Storage unit', 'Units held', 'Volume'],
                      numeric: const {2, 3},
                      rows: [
                        for (final u in units)
                          [Text('${u['facility'] ?? 'Unassigned'}'), Text('${u['storageUnit'] ?? 'â€”'}'), Text('${u['units']}'), Text(ml(u['volumeMl']))],
                      ],
                    ),
            ),
            gap,
            PanelRow(children: [
              Panel(
                title: 'Outpost collections',
                trailing: TextButton(onPressed: () => _go(context, Modules.outposts.path), child: const Text('Outposts')),
                child: outposts.isEmpty
                    ? const Text('No outpost collections recorded.')
                    : _MiniTable(
                        headers: const ['Outpost', 'Donations', 'Last 30 days', 'Volume'],
                        numeric: const {1, 2, 3},
                        rows: [
                          for (final o in outposts) [Text('${o['outpost']}'), Text('${o['donations']}'), Text('${o['last30Days']}'), Text(ml(o['volumeMl']))],
                        ],
                      ),
              ),
              Panel(
                title: 'Hospital (inpatient) deliveries',
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const Text('Inpatient requests acknowledged by ward staff, grouped by the facility entered on the request (for example PCGH).',
                      style: TextStyle(fontSize: 12)),
                  const SizedBox(height: 8),
                  if (deliveries.isEmpty)
                    const Text('No acknowledged inpatient deliveries yet.')
                  else
                    _MiniTable(
                      headers: const ['Facility', 'Deliveries', 'Volume'],
                      numeric: const {1, 2},
                      rows: [for (final x in deliveries) [Text('${x['facility'] ?? 'Not stated'}'), Text('${x['deliveries']}'), Text(ml(x['volumeMl']))]],
                    ),
                ]),
              ),
            ]),
            gap,
            PanelRow(children: [
              Panel(
                title: 'Upcoming collection schedules',
                trailing: TextButton(onPressed: () => _go(context, Modules.schedules.path), child: const Text('Schedules')),
                child: upcoming.isEmpty
                    ? const Text('No upcoming pickups.')
                    : _MiniTable(
                        headers: const ['When', 'Donor', 'Outpost', 'Status'],
                        rows: [
                          for (final s in upcoming)
                            [Text(when(s['pickupAt'])), Text('${s['donorName']}'), Text('${s['outpost'] ?? 'â€”'}'), StatusBadge('${s['status']}')],
                        ],
                      ),
              ),
              _activity('Recent activity', asMaps(a['recentActivities']), showActor: true),
            ]),
          ],
        );
      },
    );
  }

  Widget _requestStatusPanel(Map<String, dynamic> byStatus) => Panel(
        title: 'Requests by status',
        child: byStatus.isEmpty
            ? const Text('No requests yet.')
            : Wrap(spacing: 8, runSpacing: 8, children: [
                for (final s in requestStatusLabels.keys)
                  if ((byStatus[s] ?? 0) > 0)
                    Chip(
                      label: Text('${requestLabel(s)}: ${byStatus[s]}'),
                      side: BorderSide(color: toneColor(statusTone(s))),
                      visualDensity: VisualDensity.compact,
                    ),
              ]),
      );
}
