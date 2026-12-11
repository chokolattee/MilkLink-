import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import 'recipient_records.dart' show WebsiteNote;
import 'staff_request_pages.dart';

String _name(List<dynamic> parts) => parts.where((x) => x != null && '$x'.trim().isNotEmpty).join(' ');

/// Applicant name shown on application cards.
String applicantName(String kind, Map<String, dynamic> r) {
  if (kind == 'donor') {
    final p = mapOf(r['personal']);
    return _name([p['firstName'], p['lastName']]);
  }
  final g = mapOf(r['guardian']);
  return '${_name([g['firstName'], g['lastName']])} Â· child ${mapOf(r['child'])['name'] ?? 'â€”'}';
}

/// Donor or recipient applications for staff.
class ApplicationsMobile extends StatefulWidget {
  const ApplicationsMobile({super.key, required this.auth, required this.kind, this.status});
  final AuthController auth;
  final String kind;
  final String? status;

  @override
  State<ApplicationsMobile> createState() => _ApplicationsMobileState();
}

class _ApplicationsMobileState extends State<ApplicationsMobile> {
  late final MobileListQuery _q = MobileListQuery.get(
    widget.auth.api,
    '/${widget.kind}-applications',
    sortKey: 'submittedAt',
    filters: {if (widget.status != null) 'status': widget.status!},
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
      searchHint: widget.kind == 'donor' ? 'Reference or donor name' : 'Reference, guardian or child',
      emptyMessage: 'No applications match.',
      filters: const [
        MobileFilter('status', 'Status', applicationStatuses),
        MobileFilter('pdfStatus', 'Signed PDF', ['Pending', 'Generating', 'Generated', 'Failed']),
      ],
      sorts: const [MobileSort('submittedAt', 'Newest first'), MobileSort('submittedAt', 'Oldest first', ascending: true)],
      itemBuilder: (context, r) => RecordCard(
        title: '${r['referenceNumber']}',
        subtitle: applicantName(widget.kind, r),
        status: '${r['status']}',
        lines: [
          (Icons.event, 'Submitted ${day(r['submittedAt'])}'),
          (Icons.picture_as_pdf_outlined, 'Signed PDF: ${mapOf(r['pdf'])['status'] ?? 'Pending'}'),
        ],
        onTap: () => milkLinkGo(context, '/app/applications/${widget.kind}/${r['_id']}'),
      ),
    );
  }
}

// ============================================================ staff home

/// Work queues from GET /dashboard: label, icon, and the page each opens.
const staffQueues = <String, (String, IconData, String)>{
  'donorApplications': ('Donor applications to review', Icons.volunteer_activism_outlined, '/app/applications/donor'),
  'recipientApplications': ('Pending recipient applications', Icons.child_care_outlined, '/app/applications/recipient'),
  'registeredRecipients': ('Registered recipients', Icons.family_restroom_outlined, '/app/recipients'),
  'requestsToReview': ('Pending milk requests', Icons.assignment_late_outlined, '/app/requests?status=Submitted'),
  'requestsUnderReview': ('Requests under review', Icons.rate_review_outlined, '/app/requests?status=UnderReview'),
  'requestsApproved': ('Approved requests', Icons.check_circle_outline, '/app/requests?status=Approved'),
  'requestsWaitingForMilk': ('Waiting for milk', Icons.hourglass_bottom, '/app/requests?status=WaitingForMilkAvailability'),
  'readyForRelease': ('Ready for release', Icons.outbox_outlined, '/app/requests?status=ReadyForRelease'),
  'outForPickupOrDelivery': ('Out for pickup or delivery', Icons.local_shipping_outlined, '/app/requests?status=ForPickupOrDelivery'),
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
  'bagsAwaitingPasteurization': ('Bags awaiting pasteurization', Icons.local_fire_department_outlined, '/app/batches'),
  'batchesInProcess': ('Batches in process', Icons.science_outlined, '/app/batches'),
  'bottlesExpiringIn7Days': ('Bottles expiring within 7 days', Icons.warning_amber, '/app/storage'),
};

/// The queue's page when the mobile app has one, otherwise null (shown on the website only).
String? mobileTarget(String path) {
  final m = Modules.forLocation(Uri.parse(path).path);
  return m == null || m.platform == ModulePlatform.website ? null : path;
}

class StaffHome extends StatelessWidget {
  const StaffHome({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/dashboard')).data),
      builder: (context, d, _) {
        final queues = mapOf(d['queues']);
        final specs = ((d['specializations'] as List?) ?? const []).map((e) => permissionLabels['$e'] ?? '$e').join(', ');
        final q = d['requestQuantities'] is Map ? mapOf(d['requestQuantities']) : null;
        final stock = asMaps(d['stock']);
        final known = queues.entries.where((e) => staffQueues.containsKey(e.key)).toList();
        final waiting = known.where((e) => (e.value as num? ?? 0) > 0).toList();
        return [
          Inset(Text('Hello, ${auth.user!.fullName}', style: Theme.of(context).textTheme.titleLarge)),
          if (specs.isNotEmpty) Inset(Text(specs, style: Theme.of(context).textTheme.bodySmall)),
          if (known.isEmpty) const Inset(InfoBanner('No work queues match your permissions. Ask an administrator if this is unexpected.')),
          if (known.isNotEmpty && waiting.isEmpty)
            const StatusCard(title: 'All caught up', message: 'No work is waiting in your queues.', tone: StatusTone.success, icon: Icons.task_alt),
          // Queues with work waiting come first, as task cards.
          for (final e in waiting)
            RecordCard(
              leading: Icon(staffQueues[e.key]!.$2, color: MilkLinkColors.warning),
              title: staffQueues[e.key]!.$1,
              status: '${e.value}',
              lines: [if (mobileTarget(staffQueues[e.key]!.$3) == null) (Icons.desktop_windows_outlined, 'Open on the MilkLink website')],
              onTap: mobileTarget(staffQueues[e.key]!.$3) == null ? null : () => milkLinkGo(context, staffQueues[e.key]!.$3),
            ),
          if (known.length > waiting.length)
            FigureGrid(tiles: [
              for (final e in known.where((e) => (e.value as num? ?? 0) == 0))
                FigureTile(label: staffQueues[e.key]!.$1, value: '0', icon: staffQueues[e.key]!.$2),
            ]),
          if (q != null)
            SectionCard(
              title: 'Requested, approved and dispensed',
              child: FactList([('Requested', ml(q['requestedMl'] ?? 0)), ('Approved', ml(q['approvedMl'] ?? 0)), ('Dispensed', ml(q['dispensedMl'] ?? 0))]),
            ),
          if (stock.isNotEmpty)
            SectionCard(
              title: 'Milk stock by status',
              child: Column(children: [
                for (final s in stock)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text('${s['count']} ${s['unitType'] == 'Bottle' ? 'bottles' : 'bags'} Â· ${ml(s['volumeMl'])}'),
                    trailing: StatusBadge('${s['status']}'),
                  ),
              ]),
            ),
          SectionCard(
            title: 'My recent activity',
            child: asMaps(d['myActivity']).isEmpty
                ? const Text('No recent activity.')
                : Column(children: [for (final a in asMaps(d['myActivity'])) _activityTile(a)]),
          ),
        ];
      },
    );
  }
}

Widget _activityTile(Map<String, dynamic> a, {bool actor = false}) => ListTile(
      contentPadding: EdgeInsets.zero,
      leading: const Icon(Icons.history),
      title: Text(statusLabel('${a['action']}'.replaceAll('_', ' ').replaceAll('.', ' Â· '))),
      subtitle: Text([
        when(a['createdAt']),
        if (actor && a['actor'] is Map) '${a['actor']['fullName']}',
        if (a['entityType'] != null) '${a['entityType']}',
      ].join(' Â· ')),
    );

// ============================================================ admin

/// Compact admin home: figures and what is waiting for a decision. Full
/// tables and charts stay on the website.
class AdminHome extends StatelessWidget {
  const AdminHome({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    return MobileAsync<Map<String, dynamic>>(
      load: () async => mapOf((await auth.api.get('/dashboard')).data),
      builder: (context, d, _) {
        final a = mapOf(d['admin']);
        final t = mapOf(a['totals']);
        final users = mapOf(a['usersByStatus']);
        final byStatus = mapOf(a['requestsByStatus']);
        final upcoming = asMaps(a['upcomingSchedules']);
        FigureTile tile(String label, Object? v, IconData icon, [String? path]) =>
            FigureTile(label: label, value: '${v ?? 0}', icon: icon, onTap: path == null ? null : () => milkLinkGo(context, path));
        final pendingApprovals = (t['pendingDonorApplications'] as num? ?? 0) + (t['pendingRecipientApplications'] as num? ?? 0) + (t['pendingRequests'] as num? ?? 0);
        return [
          Inset(Text('Administration', style: Theme.of(context).textTheme.titleLarge)),
          StatusCard(
            title: 'Waiting for a decision',
            message: pendingApprovals == 0 ? 'Nothing is waiting for review.' : '$pendingApprovals applications and requests are waiting for review.',
            tone: pendingApprovals == 0 ? StatusTone.success : StatusTone.warning,
            icon: Icons.approval_outlined,
            action: 'Open approvals',
            onAction: () => milkLinkGo(context, Modules.approvals.path),
          ),
          Inset(Text('Donors and recipients', style: Theme.of(context).textTheme.titleMedium)),
          FigureGrid(tiles: [
            tile('Total donors', t['donors'], Icons.volunteer_activism_outlined),
            tile('Eligible donors', t['eligibleDonors'], Icons.verified_outlined),
            tile('Pending donor applications', t['pendingDonorApplications'], Icons.pending_actions, '/app/applications/donor?status=Submitted'),
            tile('Registered recipients', t['registeredRecipients'], Icons.family_restroom_outlined, Modules.recipients.path),
            tile('Pending recipient applications', t['pendingRecipientApplications'], Icons.pending_actions, '/app/applications/recipient?status=Submitted'),
            tile('Accounts awaiting activation', users['PendingActivation'], Icons.hourglass_empty),
          ]),
          Inset(Text('Milk operations', style: Theme.of(context).textTheme.titleMedium)),
          FigureGrid(tiles: [
            tile('Total donations', t['donations'], Icons.inventory_2_outlined, Modules.donations.path),
            FigureTile(label: 'Collected volume', value: ml(t['collectedVolumeMl'] ?? 0), icon: Icons.water_drop_outlined),
            tile('Pending screening', t['pendingScreening'], Icons.fact_check_outlined, Modules.donations.path),
            tile('Active batches', t['activeBatches'], Icons.science_outlined, Modules.batches.path),
            FigureTile(label: 'Available milk (${t['availableBottles'] ?? 0} bottles)', value: ml(t['availableVolumeMl'] ?? 0),
                icon: Icons.local_drink_outlined, onTap: () => milkLinkGo(context, Modules.storage.path)),
          ]),
          SectionCard(
            title: 'Requests by status',
            trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.requests.path), child: const Text('Requests')),
            child: byStatus.isEmpty
                ? const Text('No requests yet.')
                : Wrap(spacing: 8, runSpacing: 8, children: [
                    for (final s in requestStatusLabels.keys)
                      if ((byStatus[s] ?? 0) > 0)
                        ActionChip(
                          label: Text('${requestLabel(s)}: ${byStatus[s]}'),
                          side: BorderSide(color: toneColor(statusTone(s))),
                          onPressed: () => milkLinkGo(context, closedRequestStatuses.contains(s) ? '${Modules.requestHistory.path}?status=$s' : '${Modules.requests.path}?status=$s'),
                        ),
                  ]),
          ),
          SectionCard(
            title: 'Upcoming collection schedules',
            child: upcoming.isEmpty
                ? const Text('No upcoming pickups.')
                : Column(children: [
                    for (final s in upcoming)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${s['donorName']}'),
                        subtitle: Text('${when(s['pickupAt'])}${s['outpost'] == null ? '' : ' Â· ${s['outpost']}'}'),
                        trailing: StatusBadge('${s['status']}'),
                      ),
                  ]),
          ),
          SectionCard(
            title: 'Recent activity',
            child: asMaps(a['recentActivities']).isEmpty
                ? const Text('No recent activity.')
                : Column(children: [for (final x in asMaps(a['recentActivities']).take(8)) _activityTile(x, actor: true)]),
          ),
          const WebsiteNote('Reports, inventory by facility, outpost and hospital delivery tables, and user management are on the MilkLink website.'),
        ];
      },
    );
  }
}

/// Admin Approvals tab: what is waiting for a decision, newest first.
class ApprovalsMobile extends StatelessWidget {
  const ApprovalsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    Future<ApiResult> list(String path, String status) => api.get(path, query: {'status': status, 'limit': '10', 'sort': '-submittedAt'});
    return MobileAsync<List<ApiResult>>(
      load: () => Future.wait([
        list('/donor-applications', 'Submitted'),
        list('/recipient-applications', 'Submitted'),
        api.get('/batches', query: {'status': 'PendingApproval', 'limit': '10'}),
        api.get('/requests', query: {'status': 'Submitted', 'limit': '10', 'sort': '-requestDate'}),
      ]),
      builder: (context, r, _) {
        int total(ApiResult x) => (x.meta?['total'] as num?)?.toInt() ?? asMaps(x.data).length;
        Widget header(String title, ApiResult x, String path) => Inset(Row(children: [
              Expanded(child: Text('$title (${total(x)})', style: Theme.of(context).textTheme.titleMedium)),
              TextButton(onPressed: () => milkLinkGo(context, path), child: const Text('See all')),
            ]));
        final empty = r.every((x) => total(x) == 0);
        return [
          if (empty) const StatusCard(title: 'Nothing to approve', message: 'No application, batch or request is waiting.', tone: StatusTone.success, icon: Icons.task_alt),
          for (final (i, kind) in const [(0, 'donor'), (1, 'recipient')])
            if (total(r[i]) > 0) ...[
              header(kind == 'donor' ? 'Donor applications' : 'Recipient applications', r[i], '/app/applications/$kind?status=Submitted'),
              for (final a in asMaps(r[i].data))
                RecordCard(
                  title: '${a['referenceNumber']}',
                  subtitle: applicantName(kind, a),
                  status: '${a['status']}',
                  lines: [(Icons.event, 'Submitted ${day(a['submittedAt'])}')],
                  onTap: () => milkLinkGo(context, '/app/applications/$kind/${a['_id']}'),
                ),
            ],
          if (total(r[2]) > 0) ...[
            header('Batches awaiting final approval', r[2], Modules.batches.path),
            for (final b in asMaps(r[2].data))
              RecordCard(
                title: '${b['batchNumber']}',
                status: batchStatusLabels['${b['status']}'] ?? '${b['status']}',
                lines: [(Icons.event, 'Created ${day(b['createdAt'])}')],
                onTap: () => milkLinkGo(context, '${Modules.batches.path}/${b['_id']}'),
              ),
          ],
          if (total(r[3]) > 0) ...[
            header('Milk requests to review', r[3], '${Modules.requests.path}?status=Submitted'),
            for (final q in asMaps(r[3].data)) staffRequestCard(context, q),
          ],
        ];
      },
    );
  }
}
