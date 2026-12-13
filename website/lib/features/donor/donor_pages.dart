import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';
import 'address_book.dart';

const _openSchedule = openScheduleStatuses;

/// Drop-off: the post name; pickup: the address.
String _where(Map<String, dynamic> r) =>
    collectionMethodOf(r) == 'DropOff' ? '${r['outpost'] ?? ''} · ${r['pickupAddress'] ?? ''}' : '${r['pickupAddress'] ?? ''}';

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
  /// Active, Past or All: which requests the list shows.
  String _view = 'Active';

  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/schedules/mine',
    searchKeys: const ['scheduleCode', 'pickupAddress', 'outpost'],
    sortKey: 'pickupAt',
    keep: (r) => _view == 'All' || (_view == 'Active') == (openScheduleStatuses.contains(r['status']) || r['status'] == 'Collected'),
  )..load();

  /// Every request (unfiltered) for the summary figures, and the donor record for the eligibility gate.
  List<Map<String, dynamic>> _all = const [];
  Map<String, dynamic>? _donor;

  ApiClient get _api => widget.auth.api;

  @override
  void initState() {
    super.initState();
    _loadSummary();
    _api.get('/donors/me').then((r) {
      if (mounted) setState(() => _donor = mapOf(r.data));
    }).catchError((Object _) {});
  }

  Future<void> _loadSummary() async {
    try {
      final r = await _api.get('/schedules/mine');
      if (mounted) setState(() => _all = asMaps(r.data));
    } catch (_) {
      // The list below shows its own error.
    }
  }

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
      await _loadSummary();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  void _setView(String v) {
    setState(() => _view = v);
    _q.load();
  }

  Future<void> _request([String? method]) async {
    final body = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (_) => _CollectionRequestDialog(api: _api, initialMethod: method),
    );
    if (body == null) return;
    final key = body.remove('_key') as String;
    await _act(
      () => _api.post('/schedules', body: body, headers: {'Idempotency-Key': key}),
      body['collectionMethod'] == 'DropOff'
          ? 'Drop-off request submitted. Staff will confirm your schedule.'
          : 'Pickup request submitted. Staff will confirm once a collection team is available.',
    );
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
    final theme = Theme.of(context);
    final heading = theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700);
    final donor = _donor;
    // Unknown until loaded: allow choosing; the server checks eligibility on submit anyway.
    final eligible = donor == null || (donor['eligibilityStatus'] == 'Eligible' && donor['verificationStatus'] == 'Verified');
    final open = _all.where((r) => openScheduleStatuses.contains(r['status'])).toList();
    final pending = _all.where((r) => r['status'] == 'Requested').length;
    final completed = _all.where((r) => r['status'] == 'Completed' || r['status'] == 'Collected').length;
    final estimatedOpen = open.fold<num>(0, (s, r) => s + ((r['estimatedVolumeMl'] as num?) ?? 0));
    return PortalPage(
      title: 'Donate Milk',
      subtitle: 'Choose a hospital pickup or a drop-off, tell us about your milk, and follow every step until collection is complete.',
      children: [
        if (!eligible) ...[
          MemberCard(
            color: MilkLinkColors.warning.withValues(alpha: 0.08),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(Icons.hourglass_top, color: MilkLinkColors.warning, size: 32),
              const SizedBox(width: 16),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('You can request a collection once you are eligible',
                      style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text('Your eligibility is ${statusLabel('${donor['eligibilityStatus'] ?? 'Pending'}').toLowerCase()}. '
                      'The Human Milk Bank finishes your screening and review first.'),
                  TextButton.icon(
                    style: TextButton.styleFrom(padding: EdgeInsets.zero),
                    onPressed: () => milkLinkGo(context, Modules.myApplication.path),
                    icon: const Icon(Icons.arrow_forward, size: 18),
                    label: const Text('Check eligibility and screening'),
                  ),
                ]),
              ),
            ]),
          ),
          gap,
        ],
        // Step 1 of the guided flow: choose how the milk reaches the milk bank.
        Text('1. Choose how to donate', style: heading),
        const SizedBox(height: MilkLinkSpacing.md),
        MemberGrid(minWidth: 300, maxColumns: 2, children: [
          _MethodCard(
            icon: Icons.local_shipping_outlined,
            title: collectionMethodLabels['Pickup']!,
            body: 'The Pasig City General Hospital Human Milk Bank team collects milk from your home or private location. '
                'Recommended for private donors. Subject to staff confirmation and collection team availability.',
            action: 'Request hospital pickup',
            onTap: eligible ? () => _request('Pickup') : null,
            primary: true,
            badge: donor?['donorType'] == 'Private' ? 'Recommended for you' : null,
          ),
          _MethodCard(
            icon: Icons.storefront_outlined,
            title: collectionMethodLabels['DropOff']!,
            body: 'Bring your frozen milk to a Pasig City collection post on a date and time you choose. Staff confirm the schedule.',
            action: 'Schedule a drop-off',
            onTap: eligible ? () => _request('DropOff') : null,
          ),
        ]),
        const SizedBox(height: MilkLinkSpacing.xl),
        Text('2. Prepare your milk', style: heading),
        const SizedBox(height: MilkLinkSpacing.md),
        const _DonationInstructions(),
        const SizedBox(height: MilkLinkSpacing.xl),
        Text('Collection posts in Pasig City', style: heading),
        const SizedBox(height: MilkLinkSpacing.md),
        _CollectionLocations(api: _api),
        const SizedBox(height: MilkLinkSpacing.xl),
        Text('3. Track your requests', style: heading),
        const SizedBox(height: MilkLinkSpacing.md),
        MemberGrid(minWidth: 200, maxColumns: 4, gap: 16, children: [
          _SummaryFigure(icon: Icons.pending_actions, value: '${open.length}', label: 'Open requests'),
          _SummaryFigure(icon: Icons.hourglass_top, value: '$pending', label: 'Awaiting staff confirmation'),
          _SummaryFigure(icon: Icons.task_alt, value: '$completed', label: 'Collected or completed'),
          _SummaryFigure(icon: Icons.water_drop_outlined, value: formatMl(estimatedOpen), label: 'Estimated milk in open requests'),
        ]),
        gap,
        Wrap(spacing: 8, children: [
          for (final v in const ['Active', 'Past', 'All']) ChoiceChip(label: Text(v), selected: _view == v, onSelected: (_) => _setView(v)),
        ]),
        const SizedBox(height: MilkLinkSpacing.md),
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            if (_q.loading && _q.rows.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
            if (_q.error != null) return ErrorBanner(_q.error!);
            if (_q.rows.isEmpty) {
              return MemberCard(
                child: EmptyState(_view == 'Past'
                    ? 'No past collection requests yet.'
                    : 'No active collection requests. Choose a pickup or drop-off above when your milk is ready.'),
              );
            }
            return MemberGrid(minWidth: 340, maxColumns: 2, children: [
              for (final r in _q.rows)
                _RequestTracker(
                  request: r,
                  onReschedule: _openSchedule.contains(r['status']) ? () => _reschedule(r) : null,
                  onCancel: _openSchedule.contains(r['status']) ? () => _cancel(r) : null,
                ),
            ]);
          },
        ),
      ],
    );
  }
}

/// One headline figure in the request summary band.
class _SummaryFigure extends StatelessWidget {
  const _SummaryFigure({required this.icon, required this.value, required this.label});
  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      padding: const EdgeInsets.all(MilkLinkSpacing.md),
      child: Row(children: [
        CircleAvatar(radius: 22, backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12), child: Icon(icon, color: MilkLinkColors.primary)),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(value, style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
            Text(label, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ]),
    );
  }
}

/// A large choice card for one collection method. Disabled (null [onTap]) until the donor is eligible.
class _MethodCard extends StatelessWidget {
  const _MethodCard({required this.icon, required this.title, required this.body, required this.action, required this.onTap, this.primary = false, this.badge});
  final IconData icon;
  final String title;
  final String body;
  final String action;
  final VoidCallback? onTap;
  final bool primary;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      onTap: onTap,
      color: primary ? MilkLinkColors.paleBlue.withValues(alpha: 0.45) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(radius: 26, backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12), child: Icon(icon, color: MilkLinkColors.primary, size: 28)),
          const Spacer(),
          if (badge != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: MilkLinkColors.primary, borderRadius: BorderRadius.circular(12)),
              child: Text(badge!, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
            ),
        ]),
        const SizedBox(height: 14),
        Text(title, style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(body, style: theme.textTheme.bodyMedium),
        const SizedBox(height: 16),
        primary
            ? FilledButton.icon(onPressed: onTap, icon: const Icon(Icons.arrow_forward), label: Text(action))
            : OutlinedButton.icon(onPressed: onTap, icon: const Icon(Icons.arrow_forward), label: Text(action)),
      ]),
    );
  }
}

/// One collection request as an activity card: method, schedule, place,
/// the donor's estimate, and a visual tracking timeline.
class _RequestTracker extends StatelessWidget {
  const _RequestTracker({required this.request, this.onReschedule, this.onCancel});
  final Map<String, dynamic> request;
  final VoidCallback? onReschedule;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final r = request;
    final theme = Theme.of(context);
    final dropOff = collectionMethodOf(r) == 'DropOff';
    final bags = asMaps(r['estimatedBags']);
    final collector = mapOf(r['assignedPersonnel'])['fullName'] ?? mapOf(r['manualPersonnel'])['fullName'];
    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 18, color: MilkLinkColors.primary),
            const SizedBox(width: 8),
            Expanded(child: Text(text)),
          ]),
        );
    return MemberCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(dropOff ? Icons.storefront_outlined : Icons.local_shipping_outlined, color: MilkLinkColors.primary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(dropOff ? 'Drop-off' : 'Hospital pickup',
                style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          ),
          StatusBadge('${r['status']}'),
        ]),
        Text('${r['scheduleCode']}', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        line(Icons.event_outlined, when(r['pickupAt'])),
        line(Icons.place_outlined, _where(r)),
        if (collector != null) line(Icons.person_outline, 'Collector: $collector'),
        if (bags.isNotEmpty)
          line(Icons.water_drop_outlined, 'Your estimate: ${bags.length} bag(s), ${ml(r['estimatedVolumeMl'])} (not yet measured)'),
        const SizedBox(height: 8),
        StatusTimeline(collectionRequestTimeline(r)),
        if (onReschedule != null || onCancel != null)
          Wrap(spacing: 8, runSpacing: 8, children: [
            if (onReschedule != null) OutlinedButton.icon(onPressed: onReschedule, icon: const Icon(Icons.edit_calendar_outlined), label: const Text('Reschedule')),
            if (onCancel != null)
              TextButton.icon(
                onPressed: onCancel,
                style: TextButton.styleFrom(foregroundColor: MilkLinkColors.error),
                icon: const Icon(Icons.event_busy_outlined),
                label: const Text('Cancel request'),
              ),
          ]),
      ]),
    );
  }
}

/// The donation workflow in plain steps. Eligibility, screening and collection
/// decisions stay with the Human Milk Bank; this page only explains them.
class _DonationInstructions extends StatelessWidget {
  const _DonationInstructions();

  static const _steps = [
    ('Stay eligible', 'Your application and screening must be approved. Check "Eligibility and Screening" for your status.'),
    ('Express and store safely', 'Use clean, sealed milk bags. Label each bag with the date expressed and keep it frozen.'),
    ('Choose how to hand over your milk',
        'Drop it off at a collection post, or request a hospital pickup from your home. Staff confirm the schedule; pickups depend on collection team availability.'),
    ('Hand over your milk', 'Staff record each bag and its volume. You are notified when the donation is recorded and when collection is completed.'),
    ('Screening and processing', 'The milk bank receives and screens your milk. Follow each step in Donation History.'),
  ];

  static const _icons = [Icons.verified_outlined, Icons.ac_unit, Icons.alt_route, Icons.handshake_outlined, Icons.science_outlined];

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // Numbered step cards; five across on wide screens, stacking on narrow ones.
    return MemberGrid(minWidth: 200, maxColumns: 5, gap: 16, children: [
      for (var i = 0; i < _steps.length; i++)
        MemberCard(
          padding: const EdgeInsets.all(MilkLinkSpacing.md + 4),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              CircleAvatar(radius: 16, backgroundColor: MilkLinkColors.primary, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
              const Spacer(),
              Icon(_icons[i], color: MilkLinkColors.primary),
            ]),
            const SizedBox(height: 12),
            Text(_steps[i].$1, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(_steps[i].$2, style: theme.textTheme.bodySmall),
          ]),
        ),
    ]);
  }
}

/// Active collection outposts, from the milk bank's own outpost records.
class _CollectionLocations extends StatelessWidget {
  const _CollectionLocations({required this.api});
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AsyncBody<List<Map<String, dynamic>>>(
      load: () async => asMaps((await api.get('/outposts/locations')).data),
      builder: (context, list, _) {
        if (list.isEmpty) {
          return const MemberCard(child: EmptyState('No collection posts are listed yet. Request a hospital pickup instead.', icon: Icons.place_outlined));
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (list.any((o) => o['isSample'] == true))
            const InfoBanner('Posts marked "Sample" are placeholders, not verified hospital locations. '
                'Staff confirm the exact place when they approve your request.'),
          MemberGrid(minWidth: 260, maxColumns: 3, gap: 16, children: [
            for (final o in list)
              MemberCard(
                padding: const EdgeInsets.all(MilkLinkSpacing.md + 4),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    const Icon(Icons.place_outlined, color: MilkLinkColors.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text('${o['name']}', style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                    ),
                    if (o['isSample'] == true) const StatusBadge('Sample'),
                  ]),
                  const SizedBox(height: 8),
                  if ('${o['address'] ?? o['barangay'] ?? ''}'.isNotEmpty) Text('${o['address'] ?? o['barangay']}', style: theme.textTheme.bodySmall),
                  if ((o['operatingDays'] as List?)?.isNotEmpty == true || o['operatingHours'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        const Icon(Icons.schedule, size: 16, color: MilkLinkColors.text),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text([((o['operatingDays'] as List?) ?? const []).join(', '), o['operatingHours'] ?? ''].where((x) => '$x'.isNotEmpty).join(' · '),
                              style: theme.textTheme.bodySmall),
                        ),
                      ]),
                    ),
                  if (o['contactNumber'] != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Row(children: [
                        const Icon(Icons.phone_outlined, size: 16, color: MilkLinkColors.text),
                        const SizedBox(width: 6),
                        Flexible(child: Text('${o['contactNumber']}', style: theme.textTheme.bodySmall)),
                      ]),
                    ),
                ]),
              ),
          ]),
        ]);
      },
    );
  }
}

/// Donor's collection request: drop-off at a collection post, or hospital
/// pickup. Private donors see hospital pickup first. Staff confirm every request.
class _CollectionRequestDialog extends StatefulWidget {
  const _CollectionRequestDialog({required this.api, this.initialMethod});
  final ApiClient api;
  final String? initialMethod;

  @override
  State<_CollectionRequestDialog> createState() => _CollectionRequestDialogState();
}

class _CollectionRequestDialogState extends State<_CollectionRequestDialog> {
  final _key = uuidV4();

  /// Pickup: the address card the donor selected (see [PickupAddressPicker]).
  Map<String, dynamic>? _pickup;
  final _contactNumber = TextEditingController();
  final _contactPerson = TextEditingController();
  final _notes = TextEditingController();
  DateTime? _at;
  String? _method;
  String? _outpost;
  String? _donorType;
  List<Map<String, dynamic>> _posts = const [];
  bool _loading = true;
  String? _error;

  /// Registered children; the donor chooses one only when there are several.
  List<Map<String, dynamic>> _children = const [];
  String? _childId;

  /// Expected bags: the donor's estimate only. Staff measure the real bags at collection.
  final List<BagEntry> _bags = [BagEntry()];

  num get _estimatedMl => _bags.fold<num>(0, (s, b) => s + (num.tryParse(b.volume.text.trim()) ?? 0));

  @override
  void initState() {
    super.initState();
    _method = widget.initialMethod;
    _load();
  }

  Future<void> _load() async {
    try {
      final results = await Future.wait([widget.api.get('/donors/me'), widget.api.get('/outposts/locations')]);
      final donor = mapOf(results[0].data);
      if (!mounted) return;
      setState(() {
        _donorType = donor['donorType']?.toString();
        _method ??= defaultCollectionMethod(_donorType);
        _contactNumber.text = '${donor['contactNumber'] ?? ''}';
        _posts = asMaps(results[1].data);
        _children = registeredChildren(donor);
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _method ??= 'Pickup';
          _error = errorText(e);
          _loading = false;
        });
      }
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
    final method = _method ?? 'Pickup';
    final bagError = _bags.isEmpty
        ? 'Add at least one milk bag'
        : _bags.indexed.map((e) => bagVolumeError(e.$2.volume.text) == null ? null : 'Bag ${e.$1 + 1}: ${bagVolumeError(e.$2.volume.text)}').nonNulls.firstOrNull;
    final pickup = method == 'Pickup';
    final p = _pickup;
    final err = bagError ??
        (_children.length > 1 && _childId == null ? 'Choose which child this milk is for' : null) ??
        (pickup && p == null ? 'Choose or add a pickup address' : null) ??
        collectionRequestError(
          method: method,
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
    Navigator.pop(context, {
      '_key': _key,
      'collectionMethod': method,
      'pickupAt': _at!.toUtc().toIso8601String(),
      if (method == 'DropOff') 'outpost': _outpost,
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

  /// "Donation details": one card per expected bag, with live totals.
  Widget _bagSection(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(MilkLinkSpacing.md),
      decoration: BoxDecoration(color: MilkLinkColors.paleBlue.withValues(alpha: 0.35), borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('Donation details', style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        const Text('Your estimate of the bags you will donate. Staff measure each bag when they receive your milk.'),
        const SizedBox(height: 12),
        if (_children.length > 1) ...[
          DropdownButtonFormField<String>(
            initialValue: _childId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'This milk is for *'),
            items: [for (final c in _children) DropdownMenuItem(value: '${c['_id']}', child: Text('${c['name']}'))],
            onChanged: (v) => setState(() => _childId = v),
          ),
          const SizedBox(height: 12),
        ] else if (_children.length == 1) ...[
          Text('For ${_children.first['name']}', style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
        ],
        for (var i = 0; i < _bags.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: CircleAvatar(radius: 14, backgroundColor: MilkLinkColors.primary, child: Text('${i + 1}', style: const TextStyle(color: Colors.white, fontSize: 12))),
                ),
                const SizedBox(width: 12),
                SizedBox(
                  width: 150,
                  child: TextField(
                    controller: _bags[i].volume,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(labelText: 'Volume (mL) *', isDense: true),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _bags[i].label,
                    maxLength: 100,
                    decoration: const InputDecoration(labelText: 'Label (optional, e.g. date expressed)', isDense: true, counterText: ''),
                  ),
                ),
                IconButton(
                  tooltip: 'Remove bag',
                  onPressed: _bags.length == 1
                      ? null
                      : () => setState(() {
                            _bags.removeAt(i).dispose();
                          }),
                  icon: const Icon(Icons.delete_outline),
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
        Wrap(spacing: 32, runSpacing: 8, children: [
          _total('Total bags', '${_bags.length}'),
          _total('Estimated volume', formatMl(_estimatedMl)),
        ]),
      ]),
    );
  }

  Widget _total(String label, String value) => Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(value, style: Theme.of(context).textTheme.titleLarge?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700)),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);

  @override
  Widget build(BuildContext context) {
    final method = _method ?? 'Pickup';
    final dropOff = method == 'DropOff';
    final private = _donorType == 'Private';
    final selected = _posts.where((p) => p['name'] == _outpost).firstOrNull;
    // Fixed width: AlertDialog measures its content's intrinsic width, so the
    // content must not depend on LayoutBuilder-based widgets.
    return AlertDialog(
      scrollable: true,
      title: const Text('Donate milk: collection request'),
      content: SizedBox(
        width: 600,
        child: _loading
            ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator()))
            : Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                if (_error != null) ErrorBanner(_error!),
                if (private)
                  const InfoBanner('As a private donor, you can request a hospital pickup from your home or private location '
                      'instead of visiting a barangay collection post.', icon: Icons.home_outlined),
                SegmentedButton<String>(
                  segments: [
                    ButtonSegment(value: 'Pickup', label: Text(collectionMethodLabels['Pickup']!), icon: const Icon(Icons.local_shipping_outlined)),
                    ButtonSegment(value: 'DropOff', label: Text(collectionMethodLabels['DropOff']!), icon: const Icon(Icons.place_outlined)),
                  ],
                  selected: {method},
                  onSelectionChanged: (s) => setState(() {
                    _method = s.first;
                    _error = null;
                  }),
                ),
                const SizedBox(height: 16),
                if (dropOff) ...[
                  if (_posts.isEmpty)
                    const InfoBanner('No collection posts are available right now. Request a hospital pickup instead.')
                  else
                    DropdownButtonFormField<String>(
                      initialValue: _outpost,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'Collection post *'),
                      items: [
                        for (final p in _posts)
                          DropdownMenuItem(
                            value: '${p['name']}',
                            child: Text('${p['name']}${p['isSample'] == true ? ' (sample, not verified)' : ''}', overflow: TextOverflow.ellipsis),
                          ),
                      ],
                      onChanged: (v) => setState(() => _outpost = v),
                    ),
                  if (selected != null) ...[
                    const SizedBox(height: 8),
                    Text(outpostDetails(selected), style: Theme.of(context).textTheme.bodySmall),
                  ],
                ] else ...[
                  const Text('The Pasig City General Hospital Human Milk Bank team collects your milk. '
                      'Pickups are subject to staff confirmation and collection team availability.'),
                  const SizedBox(height: 12),
                  PickupAddressPicker(api: widget.api, onChanged: (a) => setState(() => _pickup = a)),
                ],
                const SizedBox(height: 16),
                _bagSection(context),
                const SizedBox(height: 16),
                OutlinedButton.icon(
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
                  decoration: InputDecoration(labelText: dropOff ? 'Notes (optional)' : 'Directions or other details (optional)'),
                ),
              ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _loading ? null : _submit, child: Text(dropOff ? 'Submit drop-off request' : 'Submit pickup request')),
      ],
    );
  }
}

// ============================================================ donations

/// Donor's donations. [history] lists every donation; otherwise only those
/// still being processed (not yet received, or received and awaiting screening).
class MyDonationsPage extends StatefulWidget {
  const MyDonationsPage({super.key, required this.auth, this.history = false, this.openId});
  final AuthController auth;
  final bool history;

  /// Donation to open on arrival (from a notification link).
  final String? openId;

  @override
  State<MyDonationsPage> createState() => _MyDonationsPageState();
}

/// Where the donation was collected: the outpost, or the recorded location.
String _location(Map<String, dynamic> d) {
  final o = '${d['collectionOutpost'] ?? ''}';
  if (o.isNotEmpty) return o;
  final l = '${mapOf(d['collectionDetails'])['location'] ?? ''}';
  return l.isEmpty ? 'Home pickup' : l;
}

class _MyDonationsPageState extends State<MyDonationsPage> {
  DateTimeRange? _range;
  String? _stage;

  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/donations/mine',
    searchKeys: const ['donationCode', 'collectionOutpost', 'collectionDetails.location'],
    sortKey: 'collectionDate',
    keep: (d) =>
        (widget.history || donationInProgress(d)) &&
        (_stage == null || donationStage(d) == _stage) &&
        inDateRange(d['collectionDate'], _range?.start, _range?.end),
  )..load().then((_) => _openFromLink());

  Map<String, dynamic>? _selected;
  List<Map<String, dynamic>> _all = const [];

  @override
  void initState() {
    super.initState();
    // Cumulative volume uses every valid donation, not just the filtered page.
    widget.auth.api.get('/donations/mine').then((r) {
      if (mounted) setState(() => _all = asMaps(r.data));
    }).catchError((Object _) {});
  }

  void _openFromLink() {
    final id = widget.openId;
    if (id == null || !mounted) return;
    final hit = _q.rows.where((r) => '${r['_id']}' == id).firstOrNull ?? _all.where((r) => '${r['_id']}' == id).firstOrNull;
    if (hit != null) setState(() => _selected = hit);
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDateRange: _range);
    if (r == null) return;
    setState(() => _range = r);
    await _q.load();
  }

  @override
  Widget build(BuildContext context) {
    final sel = _selected;
    final valid = _all.where(donationCounts).toList();
    final inProgress = _all.where(donationInProgress).length;
    return PortalPage(
      title: widget.history ? 'Donation History' : 'My Donations',
      subtitle: widget.history
          ? 'Every donation recorded for you, with its collection, screening and processing updates.'
          : 'Donations still being received or screened. Completed ones stay in Donation History.',
      children: [
        MemberGrid(minWidth: 220, maxColumns: 3, gap: 16, children: [
          _SummaryFigure(icon: Icons.water_drop_outlined, value: formatMl(donatedVolumeMl(valid)), label: 'Donated volume (valid donations only)'),
          _SummaryFigure(icon: Icons.task_alt, value: '${valid.where(donationCompleted).length}', label: 'Completed donations'),
          _SummaryFigure(icon: Icons.hourglass_top, value: '$inProgress', label: 'Being received or screened'),
        ]),
        gap,
        // Search and filters: chips and a date range instead of a table toolbar.
        Wrap(spacing: 12, runSpacing: 12, crossAxisAlignment: WrapCrossAlignment.center, children: [
          SizedBox(
            width: 280,
            child: TextField(
              decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Donation ID or location', isDense: true),
              onChanged: _q.setSearch,
            ),
          ),
          if (widget.history)
            for (final e in <String?, String>{null: 'All', ...donationStageLabels}.entries)
              ChoiceChip(
                label: Text(e.value),
                selected: _stage == e.key,
                onSelected: (_) {
                  setState(() => _stage = e.key);
                  _q.load();
                },
              ),
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range),
            label: Text(_range == null ? 'Collection date' : '${formatDate(_range!.start)} to ${formatDate(_range!.end)}'),
          ),
          if (_range != null)
            IconButton(
              tooltip: 'Clear dates',
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => _range = null);
                _q.load();
              },
            ),
          IconButton(tooltip: 'Refresh', onPressed: _q.refresh, icon: const Icon(Icons.refresh)),
        ]),
        const SizedBox(height: MilkLinkSpacing.md),
        if (sel != null) ...[_detail(sel), gap],
        ListenableBuilder(
          listenable: _q,
          builder: (context, _) {
            if (_q.loading && _q.rows.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()));
            if (_q.error != null) return ErrorBanner(_q.error!);
            if (_q.rows.isEmpty) {
              return MemberCard(
                child: EmptyState(widget.history ? 'No donations match.' : 'No donations are being processed right now.',
                    icon: Icons.water_drop_outlined),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              MemberGrid(minWidth: 320, maxColumns: 3, children: [
                for (final d in _q.rows)
                  _DonationCard(d: d, selected: '${sel?['_id']}' == '${d['_id']}', onTap: () => setState(() => _selected = d)),
              ]),
              if (_q.pages > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                    IconButton(onPressed: _q.page > 1 ? () => _q.setPage(_q.page - 1) : null, icon: const Icon(Icons.chevron_left)),
                    Text('Page ${_q.page} of ${_q.pages}'),
                    IconButton(onPressed: _q.page < _q.pages ? () => _q.setPage(_q.page + 1) : null, icon: const Icon(Icons.chevron_right)),
                  ]),
                ),
            ]);
          },
        ),
      ],
    );
  }

  Widget _detail(Map<String, dynamic> d) {
    final bags = asMaps(d['bags']);
    final theme = Theme.of(context);
    return MemberCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text('Donation ${d['donationCode']}',
                style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          ),
          StatusBadge(donationStageLabels[donationStage(d)] ?? ''),
          IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => setState(() => _selected = null)),
        ]),
        const SizedBox(height: 12),
        _VerifiedBox(
          title: 'Staff-verified collection',
          icon: Icons.verified_outlined,
          color: MilkLinkColors.success,
          child: StatLine([('Bags received', '${d['bagCount'] ?? 0}'), ('Measured volume', ml(d['totalVolumeMl'])), ('Collected', day(d['collectionDate']))]),
        ),
        if (asMaps(mapOf(d['schedule'])['estimatedBags']).isNotEmpty) ...[
          const SizedBox(height: 10),
          _VerifiedBox(
            title: 'Your estimate when requesting',
            icon: Icons.edit_note,
            color: MilkLinkColors.text,
            child: StatLine([
              ('Expected bags', '${asMaps(mapOf(d['schedule'])['estimatedBags']).length}'),
              ('Estimated volume', ml(mapOf(d['schedule'])['estimatedVolumeMl'])),
            ]),
          ),
        ],
        gap,
        FieldList([
          ('Collection time', '${day(d['collectionDate'])} ${d['collectionTime'] ?? ''}'.trim()),
          ('Collected by', mapOf(mapOf(d['collectionDetails'])['pickupPersonnel'])['fullName']?.toString()),
          ('Collection location', _location(d)),
          ('Overall status', donationStageLabels[donationStage(d)]),
          ('Counts toward your total', donationCounts(d) ? 'Yes' : 'No'),
        ], minColumnWidth: 160),
        gap,
        Text('Processing updates', style: Theme.of(context).textTheme.titleSmall),
        const SizedBox(height: 8),
        StatusTimeline(donationUpdates(d)),
        if (bags.isNotEmpty) ...[
          gap,
          Text('Bags', style: Theme.of(context).textTheme.titleSmall),
          for (final b in bags)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.water_drop_outlined, size: 20),
              title: Text('${b['bagCode']}'),
              subtitle: Text([day(b['collectionDate']), if ('${b['label'] ?? ''}'.isNotEmpty) '${b['label']}'].join(' · ')),
              trailing: Text(ml(b['volumeMl'])),
            ),
        ],
      ]),
    );
  }
}

/// One donation as an activity card: code, stage, key figures and a progress bar.
class _DonationCard extends StatelessWidget {
  const _DonationCard({required this.d, required this.selected, required this.onTap});
  final Map<String, dynamic> d;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = donationTimeline(d);
    final done = steps.where((s) => s.done).length;
    final current = steps.where((s) => s.current).firstOrNull ?? steps.lastWhere((s) => s.done, orElse: () => steps.first);
    final failed = steps.any((s) => s.failed);
    Widget line(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(children: [
            Icon(icon, size: 16, color: MilkLinkColors.text),
            const SizedBox(width: 6),
            Expanded(child: Text(text, style: theme.textTheme.bodySmall, overflow: TextOverflow.ellipsis)),
          ]),
        );
    return MemberCard(
      onTap: onTap,
      color: selected ? MilkLinkColors.paleBlue.withValues(alpha: 0.45) : null,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          CircleAvatar(radius: 20, backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.12),
              child: const Icon(Icons.water_drop_outlined, color: MilkLinkColors.primary)),
          const SizedBox(width: 12),
          Expanded(
            child: Text('${d['donationCode']}',
                style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          ),
          StatusBadge(donationStageLabels[donationStage(d)] ?? ''),
        ]),
        const SizedBox(height: 12),
        Text(ml(d['totalVolumeMl']), style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w700)),
        Text('${d['bagCount'] ?? 0} bag(s), staff-verified', style: theme.textTheme.bodySmall),
        line(Icons.event_outlined, day(d['collectionDate'])),
        line(Icons.place_outlined, _location(d)),
        const SizedBox(height: 12),
        if (steps.isNotEmpty) ...[
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: done / steps.length,
              minHeight: 6,
              color: failed ? MilkLinkColors.error : MilkLinkColors.primary,
              backgroundColor: MilkLinkColors.paleBlue,
            ),
          ),
          const SizedBox(height: 6),
          Text(current.label, style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
        ],
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(onPressed: onTap, icon: const Icon(Icons.arrow_forward, size: 18), label: const Text('View details')),
        ),
      ]),
    );
  }
}

/// Tinted box that separates staff-verified figures from the donor's estimate.
class _VerifiedBox extends StatelessWidget {
  const _VerifiedBox({required this.title, required this.icon, required this.color, required this.child});
  final String title;
  final IconData icon;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        border: Border.all(color: color.withValues(alpha: 0.3)),
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 6),
          Flexible(child: Text(title, style: Theme.of(context).textTheme.titleSmall?.copyWith(color: color))),
        ]),
        const SizedBox(height: 8),
        child,
      ]),
    );
  }
}
