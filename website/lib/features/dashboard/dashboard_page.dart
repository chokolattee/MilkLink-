import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/records.dart';
import '../member/member_home.dart';

/// Website dashboard. One page per portal, all built from real records:
/// `GET /dashboard` plus the user's own lists where the dashboard needs rows.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    switch (portalOf(auth.user!)) {
      // Donors and recipients get website-style home pages.
      case Portal.donor:
        return MemberDonorHome(auth: auth);
      case Portal.recipient:
        return MemberRecipientHome(auth: auth);
      case Portal.admin:
        return _AdminDashboard(auth: auth);
      case Portal.staff:
      case Portal.specializedStaff:
        return _StaffDashboard(auth: auth);
    }
  }
}

void _go(BuildContext context, String path) => milkLinkGo(context, path);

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
