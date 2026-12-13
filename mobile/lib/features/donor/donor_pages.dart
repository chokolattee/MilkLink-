import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/local_fetch.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/portal_widgets.dart';
import '../../components/record_list.dart';
import 'address_book_mobile.dart';

// ============================================================ home

/// Where a donation was collected: the outpost, or the recorded location.
String donationLocation(Map<String, dynamic> d) {
  final o = '${d['collectionOutpost'] ?? ''}';
  if (o.isNotEmpty) return o;
  final l = '${mapOf(d['collectionDetails'])['location'] ?? ''}';
  return l.isEmpty ? 'Home pickup' : l;
}

/// Donor home: a navy welcome header with the donation figures, big touch
/// shortcuts, then recent activity, pickups, events and announcements.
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
        final news = mapOf(d['news']);
        final app = apps.isEmpty ? null : apps.first;
        final upcoming = asMaps(d['upcomingPickups']);
        final eligibility = '${donor['eligibilityStatus'] ?? 'Pending'}';
        return [
          PortalHeader(
            greeting: 'Welcome, ${auth.user!.fullName}',
            caption: donor.isEmpty ? 'Donor' : 'Donor ${donor['donorCode']}',
            figure: ml(totals['volumeMl'] ?? 0),
            figureLabel: 'Total milk donated',
          ),
          if (donor.isEmpty) const Inset(InfoBanner('No donor record is linked to this account yet. Contact the Human Milk Bank.')),
          FigureGrid(tiles: [
            FigureTile(label: 'Completed donations', value: '${totals['completed'] ?? 0}', icon: Icons.task_alt,
                onTap: () => milkLinkGo(context, Modules.donationHistory.path)),
            FigureTile(label: 'Pending donations', value: '${totals['pending'] ?? 0}', icon: Icons.hourglass_top,
                onTap: () => milkLinkGo(context, Modules.myDonations.path)),
            FigureTile(label: 'Last donation', value: day(totals['lastCollectionDate']), icon: Icons.event_available_outlined),
            FigureTile(label: 'Upcoming pickups', value: '${upcoming.length}', icon: Icons.local_shipping_outlined,
                onTap: () => milkLinkGo(context, Modules.mySchedule.path)),
          ]),
          QuickActionGrid(actions: [
            QuickAction('Donate Milk', Icons.volunteer_activism_outlined, Modules.mySchedule.path, primary: true),
            QuickAction('Donation History', Icons.history, Modules.donationHistory.path),
            QuickAction('Events', Icons.event_outlined, Modules.events.path),
            QuickAction('Announcements', Icons.campaign_outlined, Modules.announcements.path),
            QuickAction('Articles', Icons.menu_book_outlined, Modules.articles.path),
          ]),
          SectionCard(
            title: 'Recent activity',
            trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.donationHistory.path), child: const Text('History')),
            child: donations.isEmpty
                ? const Text('No donations recorded yet.')
                : Column(children: [
                    for (final x in donations.take(3))
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.water_drop_outlined),
                        title: Text('${x['donationCode']} · ${ml(x['totalVolumeMl'])}'),
                        subtitle: Text('${day(x['collectionDate'])} · ${donationLocation(x)}'),
                        trailing: StatusBadge(donationStageLabels[donationStage(x)]!),
                        onTap: () => showDonationSheet(context, x),
                      ),
                  ]),
          ),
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
          SectionCard(
            title: 'Upcoming pickups',
            trailing: TextButton(onPressed: () => milkLinkGo(context, Modules.mySchedule.path), child: const Text('Donate')),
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
          NewsSection(title: 'Upcoming events', items: asMaps(news['events']), type: 'events'),
          NewsSection(title: 'Recent announcements', items: asMaps(news['announcements']), type: 'announcements'),
        ];
      },
    );
  }
}

// ============================================================ donations

/// My Donations ([history] false: only those still being processed) or Donation History.
class MyDonationsMobile extends StatefulWidget {
  const MyDonationsMobile({super.key, required this.auth, this.history = false, this.openId});
  final AuthController auth;
  final bool history;

  /// Donation to open on arrival (from a notification link).
  final String? openId;

  @override
  State<MyDonationsMobile> createState() => _MyDonationsMobileState();
}

/// Date windows offered as chips above the history list.
const _periods = {'all': 'All time', '30': 'Last 30 days', '90': 'Last 90 days', 'year': 'This year'};

class _MyDonationsMobileState extends State<MyDonationsMobile> {
  String _period = 'all';
  List<Map<String, dynamic>> _all = const [];

  DateTime? get _from {
    final now = DateTime.now();
    return switch (_period) {
      '30' => now.subtract(const Duration(days: 30)),
      '90' => now.subtract(const Duration(days: 90)),
      'year' => DateTime(now.year),
      _ => null,
    };
  }

  late final MobileListQuery _q = MobileListQuery(
    fetch: localFetch(
      () async {
        // `_stage` lets the filter sheet filter by overall status like any other field.
        final rows = asMaps((await widget.auth.api.get('/donations/mine')).data).map((r) => {...r, '_stage': donationStage(r)}).toList();
        _all = rows;
        if (mounted) {
          setState(() {});
          _openFromLink();
        }
        return rows;
      },
      searchKeys: const ['donationCode', 'collectionOutpost'],
      keep: (d) => (widget.history || donationInProgress(d)) && inDateRange(d['collectionDate'], _from, null),
    ),
    sortKey: 'collectionDate',
  );

  bool _opened = false;

  void _openFromLink() {
    if (_opened || widget.openId == null) return;
    final hit = _all.where((r) => '${r['_id']}' == widget.openId).firstOrNull;
    if (hit == null) return;
    _opened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) showDonationSheet(context, hit);
    });
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final valid = _all.where(donationCounts);
    return RecordList(
      query: _q,
      searchHint: 'Donation ID or outpost',
      emptyMessage: widget.history ? 'No donations match.' : 'No donations are being processed right now.',
      header: [
        if (!widget.history)
          const Inset(Text('Donations still being received or screened. Completed ones stay in Donation History.')),
        if (widget.history) ...[
          FigureGrid(tiles: [
            FigureTile(label: 'Cumulative donated', value: formatMl(donatedVolumeMl(valid)), icon: Icons.water_drop_outlined),
            FigureTile(label: 'Completed', value: '${valid.where(donationCompleted).length}', icon: Icons.task_alt),
          ]),
          const Inset(Text('Only valid collected donations count: cancelled and failed donations are left out.', style: TextStyle(fontSize: 12))),
          SizedBox(
            height: 48,
            child: ListView(scrollDirection: Axis.horizontal, padding: const EdgeInsets.symmetric(horizontal: 16), children: [
              for (final e in _periods.entries)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(e.value),
                    selected: _period == e.key,
                    onSelected: (_) {
                      setState(() => _period = e.key);
                      _q.refresh();
                    },
                  ),
                ),
            ]),
          ),
        ],
      ],
      filters: [
        if (widget.history) const MobileFilter('_stage', 'Overall status', ['InProgress', 'Completed', 'NotAccepted', 'Cancelled'], labels: donationStageLabels),
        const MobileFilter('collectionStatus', 'Collection', ['Recorded', 'Received', 'Cancelled']),
        const MobileFilter('screeningStatus', 'Screening', ['Pending', 'Cleared', 'Failed']),
      ],
      sorts: const [
        MobileSort('collectionDate', 'Newest first'),
        MobileSort('collectionDate', 'Oldest first', ascending: true),
        MobileSort('totalVolumeMl', 'Largest volume'),
      ],
      itemBuilder: (context, r) => RecordCard(
        title: '${r['donationCode']}',
        status: donationStageLabels[donationStage(r)],
        lines: [
          (Icons.event, day(r['collectionDate'])),
          (Icons.water_drop_outlined, '${ml(r['totalVolumeMl'])} · ${r['bagCount'] ?? 0} bags'),
          (Icons.place_outlined, donationLocation(r)),
        ],
        onTap: () => showDonationSheet(context, r),
      ),
    );
  }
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
          ('Donation ID', '${d['donationCode']}'),
          ('Collected', day(d['collectionDate'])),
          ('Bags', '${d['bagCount'] ?? 0}'),
          ('Total volume', ml(d['totalVolumeMl'])),
          ('Collection location', donationLocation(d)),
          ('Overall status', donationStageLabels[donationStage(d)]),
          ('Counts toward your total', donationCounts(d) ? 'Yes' : 'No'),
        ]),
        Text('Processing updates', style: Theme.of(ctx).textTheme.titleMedium),
        const SizedBox(height: 12),
        ProgressTimeline(donationUpdates(d)),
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

  /// Donor record for the eligibility gate, and every request for the summary
  /// figures (same rules as the website's Donate Milk page).
  Map<String, dynamic>? _donor;
  List<Map<String, dynamic>> _all = const [];

  @override
  void initState() {
    super.initState();
    _api.get('/donors/me').then((r) {
      if (mounted) setState(() => _donor = mapOf(r.data));
    }).catchError((Object _) {});
    _loadSummary();
  }

  Future<void> _loadSummary() async {
    try {
      final r = await _api.get('/schedules/mine');
      if (mounted) setState(() => _all = asMaps(r.data));
    } catch (_) {
      // The list shows its own error.
    }
  }

  Future<void> _reload() async {
    await _q.refresh();
    await _loadSummary();
  }

  /// Unknown until loaded: allow; the server checks eligibility on submit anyway.
  bool get _eligible {
    final d = _donor;
    return d == null || (d['eligibilityStatus'] == 'Eligible' && d['verificationStatus'] == 'Verified');
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  /// Step 1, as on the website: choose hospital pickup or drop-off first.
  Future<void> _chooseMethod() async {
    final method = await showActionSheet<String>(context, title: 'Choose how to donate', actions: [
      SheetAction('Pickup', collectionMethodLabels['Pickup']!, Icons.local_shipping_outlined),
      SheetAction('DropOff', collectionMethodLabels['DropOff']!, Icons.storefront_outlined),
    ]);
    if (method != null && mounted) await _request(method);
  }

  Future<void> _request([String? method]) async {
    final body = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _CollectionRequestSheet(api: _api, initialMethod: method),
    );
    if (body == null || !mounted) return;
    final key = body.remove('_key') as String;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await _api.post('/schedules', body: body, headers: {'Idempotency-Key': key});
      messenger.showSnackBar(SnackBar(
          content: Text(body['collectionMethod'] == 'DropOff'
              ? 'Drop-off request submitted. Staff will confirm your schedule.'
              : 'Pickup request submitted. Staff will confirm once a collection team is available.')));
      await _reload();
    } on ApiException catch (e) {
      // Offline: keep the request on the device; the queue sends it with the same Idempotency-Key.
      final queue = widget.auth.offline;
      if (e.isNetwork && queue != null) {
        await queue.enqueue(
            id: key,
            label: '${body['collectionMethod'] == 'DropOff' ? 'Drop-off' : 'Pickup'} request for ${when(body['pickupAt'])}',
            path: '/schedules',
            body: body);
        messenger.showSnackBar(const SnackBar(content: Text('No connection. The request is saved on this device and will be sent automatically.')));
        return;
      }
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(errorText(e))));
    }
  }

  /// The request's tracking timeline (same steps as the website's request card).
  Future<void> _showProgress(Map<String, dynamic> r) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text('${r['scheduleCode']}', style: Theme.of(ctx).textTheme.titleLarge)),
                StatusBadge('${r['status']}'),
              ]),
              const SizedBox(height: 4),
              Text('${collectionMethodLabels[collectionMethodOf(r)]} · ${when(r['pickupAt'])}'),
              const SizedBox(height: 12),
              ProgressTimeline(collectionRequestTimeline(r)),
            ]),
          ),
        ),
      );

  Future<void> _actions(Map<String, dynamic> r) async {
    final choice = await showActionSheet<String>(context, title: '${r['scheduleCode']}', actions: const [
      SheetAction('reschedule', 'Reschedule', Icons.edit_calendar_outlined),
      SheetAction('cancel', 'Cancel request', Icons.event_busy_outlined, destructive: true),
    ]);
    if (!mounted || choice == null) return;
    if (choice == 'reschedule') {
      final at = await pickFutureDateTime(context, initial: parseDate(r['pickupAt']));
      if (at == null || !mounted) return;
      final reason = await showReasonSheet(context, title: 'Reschedule pickup', message: 'New time: ${formatDateTime(at)}', confirm: 'Reschedule');
      if (reason == null || !mounted) return;
      await runAction(context, () => _api.post('/schedules/${r['_id']}/reschedule', body: {'pickupAt': at.toUtc().toIso8601String(), 'reason': reason}),
          'Pickup rescheduled.', reload: _reload);
    } else {
      final reason = await showReasonSheet(context,
          title: 'Cancel pickup ${r['scheduleCode']}?', message: 'Staff are notified.', confirm: 'Cancel pickup', destructive: true);
      if (reason == null || !mounted) return;
      await runAction(context, () => _api.post('/schedules/${r['_id']}/cancel', body: {'reason': reason}), 'Pickup cancelled.', reload: _reload);
    }
  }

  @override
  Widget build(BuildContext context) {
    final eligible = _eligible;
    final donor = _donor;
    final open = _all.where((r) => openScheduleStatuses.contains(r['status'])).toList();
    final pending = _all.where((r) => r['status'] == 'Requested').length;
    final completed = _all.where((r) => r['status'] == 'Completed' || r['status'] == 'Collected').length;
    final estimatedOpen = open.fold<num>(0, (s, r) => s + ((r['estimatedVolumeMl'] as num?) ?? 0));
    return Scaffold(
      backgroundColor: Colors.transparent,
      // Disabled until the donor is eligible, as on the website.
      floatingActionButton: eligible
          ? FloatingActionButton.extended(onPressed: _chooseMethod, icon: const Icon(Icons.add), label: const Text('Donate milk'))
          : null,
      body: RecordList(
        query: _q,
        searchHint: 'Reference, address or post',
        emptyMessage: 'No collection requests yet. Request a pickup or drop-off when you have milk ready.',
        header: [
          if (!eligible && donor != null)
            StatusCard(
              title: 'You can request a collection once you are eligible',
              status: '${donor['eligibilityStatus'] ?? 'Pending'}',
              icon: Icons.hourglass_top,
              message: 'Your eligibility is ${statusLabel('${donor['eligibilityStatus'] ?? 'Pending'}').toLowerCase()}. '
                  'The Human Milk Bank finishes your screening and review first.',
              action: 'Check eligibility and screening',
              onAction: () => milkLinkGo(context, Modules.screening.path),
            ),
          FigureGrid(tiles: [
            FigureTile(label: 'Open requests', value: '${open.length}', icon: Icons.pending_actions),
            FigureTile(label: 'Awaiting staff confirmation', value: '$pending', icon: Icons.hourglass_top),
            FigureTile(label: 'Collected or completed', value: '$completed', icon: Icons.task_alt),
            FigureTile(label: 'Estimated milk in open requests', value: formatMl(estimatedOpen), icon: Icons.water_drop_outlined),
          ]),
          const _HowToDonateCard(),
          _LocationsCard(api: _api),
          Inset(Text('My collection requests', style: Theme.of(context).textTheme.titleMedium)),
        ],
        filters: const [
          MobileFilter('status', 'Status', scheduleStatusFlow),
        ],
        sorts: const [MobileSort('pickupAt', 'Latest first'), MobileSort('pickupAt', 'Earliest first', ascending: true)],
        itemBuilder: (context, r) {
          final open = openScheduleStatuses.contains(r['status']);
          final collector = mapOf(r['assignedPersonnel'])['fullName'] ?? mapOf(r['manualPersonnel'])['fullName'];
          final dropOff = collectionMethodOf(r) == 'DropOff';
          return RecordCard(
            title: when(r['pickupAt']),
            subtitle: '${r['scheduleCode']} · ${collectionMethodLabels[collectionMethodOf(r)]}',
            status: '${r['status']}',
            lines: [
              (dropOff ? Icons.storefront_outlined : Icons.place_outlined,
                  dropOff ? '${r['outpost'] ?? ''} · ${r['pickupAddress'] ?? ''}' : '${r['pickupAddress'] ?? ''}'),
              if (collector != null) (Icons.person_outline, 'Collector: $collector'),
              if (asMaps(r['estimatedBags']).isNotEmpty)
                (Icons.water_drop_outlined, 'Your estimate: ${asMaps(r['estimatedBags']).length} bag(s), ${ml(r['estimatedVolumeMl'])} (not yet measured)'),
            ],
            onTap: () => _showProgress(r),
            onActions: open ? () => _actions(r) : null,
          );
        },
      ),
    );
  }
}

/// Donation steps, folded so the pickup list stays near the top on a phone.
class _HowToDonateCard extends StatelessWidget {
  const _HowToDonateCard();

  static const _steps = [
    ('Stay eligible', 'Your application and screening must be approved first.'),
    ('Express and store safely', 'Use clean, sealed milk bags labelled with the date. Keep them frozen.'),
    ('Choose drop-off or pickup', 'Tap "Donate milk". Drop off at a collection post, or request a hospital pickup from home. Staff confirm the schedule.'),
    ('Hand over your milk', 'Staff record each bag. You are notified when it is recorded and when collection is completed.'),
    ('Follow processing', 'Receiving and screening updates appear in Donation History.'),
  ];

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.info_outline, color: MilkLinkColors.primary),
        title: const Text('How to donate'),
        initiallyExpanded: false,
        children: [
          for (var i = 0; i < _steps.length; i++)
            ListTile(
              leading: CircleAvatar(radius: 13, backgroundColor: MilkLinkColors.primary, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12))),
              title: Text(_steps[i].$1),
              subtitle: Text(_steps[i].$2),
            ),
        ],
      ),
    );
  }
}

/// Active collection outposts from the milk bank's records.
class _LocationsCard extends StatefulWidget {
  const _LocationsCard({required this.api});
  final ApiClient api;

  @override
  State<_LocationsCard> createState() => _LocationsCardState();
}

class _LocationsCardState extends State<_LocationsCard> {
  late final Future<List<Map<String, dynamic>>> _load = widget.api.get('/outposts/locations').then((r) => asMaps(r.data));

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        leading: const Icon(Icons.place_outlined, color: MilkLinkColors.primary),
        title: const Text('Collection locations'),
        children: [
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _load,
            builder: (context, snap) {
              if (snap.hasError) return const ListTile(title: Text('Locations could not be loaded.'));
              if (!snap.hasData) return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
              final list = snap.data!;
              if (list.isEmpty) return const ListTile(title: Text('No collection posts are listed yet. Request a hospital pickup instead.'));
              return Column(children: [
                if (list.any((o) => o['isSample'] == true))
                  const ListTile(
                    dense: true,
                    leading: Icon(Icons.info_outline),
                    title: Text('Posts marked "Sample" are placeholders, not verified hospital locations.'),
                  ),
                for (final o in list)
                  ListTile(
                    title: Text('${o['name']}'),
                    subtitle: Text(outpostDetails(o)),
                    trailing: o['isSample'] == true ? const StatusBadge('Sample') : null,
                  ),
              ]);
            },
          ),
        ],
      ),
    );
  }
}

/// Collection request on the phone: drop-off at a collection post or hospital
/// pickup. Private donors see hospital pickup first. Staff confirm every request.
class _CollectionRequestSheet extends StatefulWidget {
  const _CollectionRequestSheet({required this.api, this.initialMethod});
  final ApiClient api;

  /// 'Pickup' or 'DropOff' when the donor chose a method card first.
  final String? initialMethod;

  @override
  State<_CollectionRequestSheet> createState() => _CollectionRequestSheetState();
}

class _CollectionRequestSheetState extends State<_CollectionRequestSheet> {
  final _key = uuidV4();

  /// Pickup: the address card the donor selected (see [PickupAddressPickerMobile]).
  Map<String, dynamic>? _pickup;
  final _contactNumber = TextEditingController();
  final _contactPerson = TextEditingController();
  final _notes = TextEditingController();
  DateTime? _at;
  String _method = 'Pickup';
  String? _outpost;
  String? _donorType;
  List<Map<String, dynamic>> _posts = const [];
  bool _loading = true;
  String? _error;

  /// Registered children; the donor chooses one only when there are several.
  List<Map<String, dynamic>> _children = const [];
  String? _childId;

  /// Expected bags: the donor's estimate only (same rules as the website).
  /// Staff measure the real bags at collection.
  final List<BagEntry> _bags = [BagEntry()];

  num get _estimatedMl => _bags.fold<num>(0, (s, b) => s + (num.tryParse(b.volume.text.trim()) ?? 0));

  @override
  void initState() {
    super.initState();
    if (widget.initialMethod != null) _method = widget.initialMethod!;
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([widget.api.get('/donors/me'), widget.api.get('/outposts/locations')]);
      final donor = mapOf(results[0].data);
      if (!mounted) return;
      setState(() {
        _donorType = donor['donorType']?.toString();
        _method = widget.initialMethod ?? defaultCollectionMethod(_donorType);
        _contactNumber.text = '${donor['contactNumber'] ?? ''}';
        _posts = asMaps(results[1].data);
        _children = registeredChildren(donor);
        _loading = false;
      });
    } catch (e) {
      // Offline: pickup still works (the request is queued); posts need a connection.
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    for (final c in [_contactNumber, _contactPerson, _notes]) {
      c.dispose();
    }
    for (final b in _bags) {
      b.dispose();
    }
    super.dispose();
  }

  void _submit() {
    final pickup = _method == 'Pickup';
    final p = _pickup;
    final bagError = _bags.isEmpty
        ? 'Add at least one milk bag'
        : _bags.indexed.map((e) => bagVolumeError(e.$2.volume.text) == null ? null : 'Bag ${e.$1 + 1}: ${bagVolumeError(e.$2.volume.text)}').nonNulls.firstOrNull;
    final err = bagError ??
        (_children.length > 1 && _childId == null ? 'Choose which child this milk is for' : null) ??
        (pickup && p == null ? 'Choose or add a pickup address' : null) ??
        collectionRequestError(
          method: _method,
          at: _at,
          outpost: _outpost,
          address: pickup ? pickupAddressLine(p!) : '',
          contact: pickup ? '${p!['contactNumber'] ?? ''}' : _contactNumber.text,
        );
    if (err != null) {
      setState(() => _error = err);
      return;
    }
    final oneOff = pickup && p!['_id'] == null;
    Navigator.pop(context, <String, dynamic>{
      '_key': _key,
      'collectionMethod': _method,
      'pickupAt': _at!.toUtc().toIso8601String(),
      if (_method == 'DropOff') 'outpost': _outpost,
      // Saved address: the server snapshots it by id. One-off: send the details themselves.
      if (pickup && !oneOff) 'addressId': p!['_id'],
      if (oneOff) ...{
        'pickupAddress': [pickupAddressLine(p), if ('${p['landmark'] ?? ''}'.isNotEmpty) 'Landmark: ${p['landmark']}'].join(' · '),
        'contactNumber': p['contactNumber'],
        'contactPerson': p['contactPerson'],
      },
      if (!pickup && _contactNumber.text.trim().isNotEmpty) 'contactNumber': _contactNumber.text.trim(),
      if (!pickup && _contactPerson.text.trim().isNotEmpty) 'contactPerson': _contactPerson.text.trim(),
      if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim(),
      // With one child the server links it automatically.
      if (_childId != null) 'childId': _childId,
      'estimatedBags': [
        for (final b in _bags) {'volumeMl': num.parse(b.volume.text.trim()), if (b.label.text.trim().isNotEmpty) 'label': b.label.text.trim()},
      ],
    });
  }

  /// "Donation details": one stacked card per expected bag, with live totals.
  Widget _bagSection(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: MilkLinkColors.paleBlue.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(12)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Donation details', style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        Text('Your estimate of the bags you will donate. Staff measure each bag when they receive your milk.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        if (_children.length == 1) ...[
          Text('For ${_children.first['name']}', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
        ],
        for (var i = 0; i < _bags.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  CircleAvatar(radius: 13, backgroundColor: MilkLinkColors.primary, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12))),
                  const SizedBox(width: 8),
                  Expanded(child: Text('Bag ${i + 1}', style: theme.textTheme.titleSmall)),
                  IconButton(
                    tooltip: 'Remove bag',
                    onPressed: _bags.length == 1 ? null : () => setState(() => _bags.removeAt(i).dispose()),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ]),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextField(
                    controller: _bags[i].volume,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Volume (mL) *', isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: TextField(
                    controller: _bags[i].label,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Label (optional, e.g. date expressed)', isDense: true, counterText: ''),
                  ),
                ),
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _bags.length >= 100 ? null : () => setState(() => _bags.add(BagEntry())),
            icon: const Icon(Icons.add),
            label: const Text('Add another bag'),
          ),
        ),
        const Divider(),
        Row(children: [
          Expanded(child: _total('Total bags', '${_bags.length}')),
          Expanded(child: _total('Estimated volume', formatMl(_estimatedMl))),
        ]),
      ]),
    );
  }

  Widget _total(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);

  @override
  Widget build(BuildContext context) {
    final dropOff = _method == 'DropOff';
    final selected = _posts.where((p) => p['name'] == _outpost).firstOrNull;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: _loading
              ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('Donate milk', style: Theme.of(context).textTheme.titleLarge),
                  const SizedBox(height: 12),
                  if (_error != null) ...[
                    Text(_error!, style: const TextStyle(color: MilkLinkColors.error)),
                    const SizedBox(height: 8),
                  ],
                  if (_donorType == 'Private') ...[
                    const Text('As a private donor, you can request a hospital pickup from your home or private location '
                        'instead of visiting a barangay collection post.'),
                    const SizedBox(height: 12),
                  ],
                  // Radio list, not a segmented button: both labels fit on narrow phones.
                  RadioGroup<String>(
                    groupValue: _method,
                    onChanged: (v) => setState(() {
                      _method = v ?? _method;
                      _error = null;
                    }),
                    child: Column(children: [
                      for (final m in const ['Pickup', 'DropOff'])
                        RadioListTile<String>(
                          contentPadding: EdgeInsets.zero,
                          value: m,
                          title: Text(collectionMethodLabels[m]!),
                          subtitle: Text(m == 'Pickup'
                              ? 'The hospital team collects from your address. Subject to staff confirmation and team availability.'
                              : 'Bring your milk to a collection post on a date and time you choose.'),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  if (_children.length > 1) ...[
                    DropdownButtonFormField<String>(
                      initialValue: _childId,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'This milk is for *'),
                      items: [for (final c in _children) DropdownMenuItem(value: '${c['_id']}', child: Text('${c['name']}'))],
                      onChanged: (v) => setState(() => _childId = v),
                    ),
                    const SizedBox(height: 12),
                  ],
                  if (dropOff) ...[
                    if (_posts.isEmpty)
                      const Text('No collection posts are available right now. Request a hospital pickup instead.')
                    else
                      DropdownButtonFormField<String>(
                        initialValue: _outpost,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Collection post *'),
                        items: [
                          for (final p in _posts)
                            DropdownMenuItem(
                              value: '${p['name']}',
                              child: Text('${p['name']}${p['isSample'] == true ? ' (sample)' : ''}', overflow: TextOverflow.ellipsis),
                            ),
                        ],
                        onChanged: (v) => setState(() => _outpost = v),
                      ),
                    if (selected != null) ...[
                      const SizedBox(height: 6),
                      Text(outpostDetails(selected), style: Theme.of(context).textTheme.bodySmall),
                      if (selected['isSample'] == true)
                        Text('Sample post: not a verified hospital location.', style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ] else
                    PickupAddressPickerMobile(api: widget.api, onChanged: (a) => setState(() => _pickup = a)),
                  const SizedBox(height: 12),
                  _bagSection(context),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    style: wideOutlined,
                    icon: const Icon(Icons.schedule),
                    label: Text(_at == null ? (dropOff ? 'Choose drop-off date and time *' : 'Choose preferred pickup date and time *') : formatDateTime(_at)),
                    onPressed: () async {
                      final at = await pickFutureDateTime(context, initial: _at);
                      if (at != null) setState(() => _at = at);
                    },
                  ),
                  const SizedBox(height: 12),
                  // Pickups take the contact from the selected address card.
                  if (dropOff) ...[
                    TextField(
                      controller: _contactNumber,
                      maxLength: 20,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(labelText: 'Contact number'),
                    ),
                    TextField(controller: _contactPerson, maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person, if not you (optional)')),
                  ],
                  TextField(
                    controller: _notes,
                    maxLength: 2000,
                    maxLines: 3,
                    minLines: 1,
                    decoration: InputDecoration(labelText: dropOff ? 'Notes (optional)' : 'Directions or other details (optional)'),
                  ),
                  const SizedBox(height: 8),
                  FilledButton(style: wideButton, onPressed: _submit, child: Text(dropOff ? 'Submit drop-off request' : 'Submit pickup request')),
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
                        subtitle: Text([day(r['date']), if (r['notes'] != null) '${r['notes']}'].join(' · ')),
                        trailing: StatusBadge('${r['result']}'),
                      ),
                  ]),
          ),
        ];
      },
    );
  }
}
