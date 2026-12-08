import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'operations_common.dart';

/// Work-queue labels and the page each one opens.
const queueInfo = <String, (String, String)>{
  'donorApplications': ('Donor applications to review', '/app/applications/donor'),
  'recipientApplications': ('Recipient applications to review', '/app/applications/recipient'),
  'pickupRequests': ('Pickup requests to confirm', '/app/schedules'),
  'pickupsToday': ('Pickups today', '/app/schedules'),
  'myPickupsToday': ('My pickups today', '/app/schedules'),
  'donationsToReceive': ('Donations to receive', '/app/donations'),
  'pendingTransfers': ('Storage transfers to confirm', '/app/storage'),
  'screeningPending': ('Donations awaiting screening decision', '/app/donations'),
  'labTestsWaiting': ('Batches awaiting lab tests', '/app/batches'),
  'bagsAwaitingPasteurization': ('Bags awaiting pasteurization', '/app/batches/new'),
  'batchesInProcess': ('Batches in process', '/app/batches'),
  'requestsToReview': ('Milk requests to review', '/app/requests'),
  'requestsWaitingForMilk': ('Requests waiting for milk', '/app/requests'),
  'requestsToAllocate': ('Requests to allocate', '/app/requests'),
  'requestsToPrepare': ('Requests to prepare', '/app/requests'),
  'bottlesExpiringIn7Days': ('Bottles expiring within 7 days', '/app/storage'),
  'readyForRelease': ('Ready for release', '/app/requests'),
  'outForPickupOrDelivery': ('Out for pickup or delivery', '/app/requests'),
  'myDeliveries': ('My deliveries', '/app/requests'),
};

const portalTitles = {
  'donor': 'Donor portal',
  'recipient': 'Recipient portal',
  'staff': 'Staff portal',
  'specialized': 'Specialized staff portal',
  'admin': 'Admin portal',
};

/// Role portal built from GET /dashboard.
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  Map<String, dynamic>? _d;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.auth.api.get('/dashboard');
      setState(() {
        _d = Map<String, dynamic>.from(r.data as Map);
        _error = null;
      });
    } catch (e) {
      setState(() => _error = errorText(e));
    }
  }

  Widget _tile(String label, String value, {String? path, IconData icon = Icons.insights_outlined}) => SizedBox(
        width: 260,
        child: Card(
          child: ListTile(
            leading: Icon(icon),
            title: Text(value, style: Theme.of(context).textTheme.titleLarge),
            subtitle: Text(label),
            onTap: path == null ? null : () => context.go(path),
          ),
        ),
      );

  List<Widget> _donor(Map<String, dynamic> d) {
    final donor = d['donor'] as Map?;
    if (donor == null) return [const InfoBanner('No donor record is linked to this account yet.')];
    final dn = (d['donations'] as Map?) ?? const {};
    return [
      Wrap(spacing: 8, runSpacing: 8, children: [
        _tile('Donor code', '${donor['donorCode']}', icon: Icons.badge_outlined),
        _tile('Eligibility', '${donor['eligibilityStatus']}', icon: Icons.verified_outlined),
        _tile('Total donated', formatMl(dn['volumeMl'] ?? 0), path: '/app/my-donations', icon: Icons.water_drop_outlined),
        _tile('Donations', '${dn['count'] ?? 0}', path: '/app/my-donations', icon: Icons.inventory_2_outlined),
      ]),
      const SizedBox(height: 12),
      Text('Upcoming pickups', style: Theme.of(context).textTheme.titleLarge),
      if (asMaps(d['upcomingPickups']).isEmpty) const Text('None scheduled.'),
      ...asMaps(d['upcomingPickups']).map((s) => ListTile(
            dense: true,
            leading: const Icon(Icons.event),
            title: Text(formatDateTime(parseDate(s['pickupAt']))),
            trailing: StatusBadge('${s['status']}'),
            onTap: () => context.go('/app/my-donations'),
          )),
    ];
  }

  List<Widget> _recipient(Map<String, dynamic> d) {
    final r = d['recipient'] as Map?;
    if (r == null) return [const InfoBanner('No recipient record is linked to this account yet.')];
    final a = d['assessment'] as Map?;
    final req = d['latestRequest'] as Map?;
    return [
      Wrap(spacing: 8, runSpacing: 8, children: [
        _tile('Child', '${r['childName']}', icon: Icons.child_care_outlined),
        _tile('Recipient status', '${r['status']}', icon: Icons.verified_outlined),
        _tile(
          a == null ? 'No assessment yet' : 'Assessed until ${formatDate(parseDate(a['periodEnd']))}',
          a == null ? '-' : formatMl(a['assessedQuantityMl']),
          icon: Icons.assignment_turned_in_outlined,
        ),
        _tile(
          req == null ? 'No request yet' : 'Latest request ${req['requestNumber']}',
          req == null ? '-' : '${req['status']}',
          path: req == null ? '/app/my-requests' : '/app/requests/${req['_id']}',
          icon: Icons.baby_changing_station_outlined,
        ),
      ]),
    ];
  }

  List<Widget> _staff(Map<String, dynamic> d) {
    final queues = Map<String, dynamic>.from((d['queues'] as Map?) ?? const {});
    final stock = asMaps(d['stock']);
    final admin = d['admin'] as Map?;
    final specs = (d['specializations'] as List?)?.map((e) => permissionLabels['$e'] ?? '$e').join(', ');
    return [
      if (specs != null && specs.isNotEmpty) Text('Specializations: $specs'),
      const SizedBox(height: 8),
      Text('Work queues', style: Theme.of(context).textTheme.titleLarge),
      if (queues.isEmpty) const Text('No work queues for your permissions.'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: queues.entries.map((e) {
          final info = queueInfo[e.key];
          return _tile(info?.$1 ?? e.key, '${e.value}', path: info?.$2, icon: (e.value as num? ?? 0) > 0 ? Icons.pending_actions : Icons.check_circle_outline);
        }).toList(),
      ),
      if (stock.isNotEmpty) ...[
        const SizedBox(height: 12),
        Text('Milk stock', style: Theme.of(context).textTheme.titleLarge),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: stock
              .map((s) => Chip(label: Text('${s['unitType'] == 'Bottle' ? 'Bottles' : 'Bags'} · ${s['status']}: ${s['count']} · ${formatMl(s['volumeMl'])}')))
              .toList(),
        ),
      ],
      if (admin != null) ...[
        const SizedBox(height: 12),
        Text('Administration', style: Theme.of(context).textTheme.titleLarge),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final e in Map<String, dynamic>.from((admin['activeUsersByRole'] as Map?) ?? const {}).entries)
            _tile('Active ${e.key} accounts', '${e.value}', path: '/app/users', icon: Icons.people_outline),
          _tile('Accounts awaiting activation', '${(admin['usersByStatus'] as Map?)?['PendingActivation'] ?? 0}', path: '/app/users', icon: Icons.hourglass_empty),
          _tile('Open milk requests', '${admin['openRequests'] ?? 0}', path: '/app/requests', icon: Icons.assignment_outlined),
        ]),
      ],
    ];
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.auth.user!;
    final d = _d;
    final news = (d?['news'] as Map?) ?? const {};
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Text('Welcome, ${u.fullName}', style: Theme.of(context).textTheme.headlineMedium),
        Text(portalTitles['${d?['portal']}'] ?? u.role),
        const SizedBox(height: 12),
        if (_error != null) ErrorBanner(_error!),
        if (d == null && _error == null) const LinearProgressIndicator(),
        if (d != null) ...switch ('${d['portal']}') {
          'donor' => _donor(d),
          'recipient' => _recipient(d),
          _ => _staff(d),
        },
        if (asMaps(news['announcements']).isNotEmpty || asMaps(news['events']).isNotEmpty) ...[
          const SizedBox(height: 16),
          Row(children: [
            Expanded(child: Text('News', style: Theme.of(context).textTheme.titleLarge)),
            TextButton(onPressed: () => context.go('/app/news'), child: const Text('See all')),
          ]),
          ...asMaps(news['announcements']).map((a) => ListTile(
                dense: true,
                leading: const Icon(Icons.campaign_outlined),
                title: Text('${a['title']}'),
                subtitle: Text(formatDate(parseDate(a['publicationDate']))),
                onTap: () => context.go('/app/news'),
              )),
          ...asMaps(news['events']).map((e) => ListTile(
                dense: true,
                leading: const Icon(Icons.event_outlined),
                title: Text('${e['title']}'),
                subtitle: Text('${formatDate(parseDate(e['date']))} · ${e['venue']}'),
                onTap: () => context.go('/app/news'),
              )),
        ],
      ]),
    );
  }
}
