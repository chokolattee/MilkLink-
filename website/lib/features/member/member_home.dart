import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/records.dart';
import '../content/reader_pages.dart';

/// Personalised home pages of the donor and recipient website. Each reads the
/// same real records as before (`GET /dashboard`, the user's own lists,
/// upcoming events) and presents them as landing-page sections: a welcome
/// banner with the main action, a visual summary, recent activity as cards,
/// events with registration, news, and links to profile and notifications.

void _go(BuildContext context, String path) => milkLinkGo(context, path);

Future<List<Map<String, dynamic>>> _optional(Future<ApiResult> call) async {
  try {
    return asMaps((await call).data);
  } catch (_) {
    return const []; // a side list never blocks the home page
  }
}

String _greeting() {
  final h = DateTime.now().hour;
  return h < 12 ? 'Good morning' : (h < 18 ? 'Good afternoon' : 'Good evening');
}

String _firstName(AuthController auth) {
  final name = auth.user!.fullName.trim();
  return name.isEmpty ? 'there' : name.split(RegExp(r'\s+')).first;
}

/// Upcoming events with live registration state, for the events section.
Future<List<Map<String, dynamic>>> _upcomingEvents(ApiClient api) =>
    _optional(api.get('/content/events', query: {'upcoming': 'true', 'limit': '3', 'page': '1'}));

// ================================================================ donor

class MemberDonorHome extends StatelessWidget {
  const MemberDonorHome({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait([
        api.get('/dashboard').then((r) => mapOf(r.data)),
        _optional(api.get('/donations/mine')),
        _optional(api.get('/notifications', query: {'limit': '4'})),
        _optional(api.get('/donor-applications/mine')),
        _upcomingEvents(api),
        _optional(api.get('/schedules/mine')),
      ]),
      builder: (context, data, reload) {
        final d = data[0] as Map<String, dynamic>;
        final donations = data[1] as List<Map<String, dynamic>>;
        final notes = data[2] as List<Map<String, dynamic>>;
        final apps = data[3] as List<Map<String, dynamic>>;
        final events = data[4] as List<Map<String, dynamic>>;
        final requests = data[5] as List<Map<String, dynamic>>;
        final donor = mapOf(d['donor']);
        final totals = mapOf(d['donations']);
        final app = apps.isEmpty ? null : apps.first;
        final news = mapOf(d['news']);
        final eligible = donor['eligibilityStatus'] == 'Eligible' && donor['verificationStatus'] == 'Verified';
        // Soonest open collection request; otherwise the most recent one.
        final openRequests = requests.where((s) => openScheduleStatuses.contains(s['status'])).toList()
          ..sort((a, b) => (parseDate(a['pickupAt']) ?? DateTime(0)).compareTo(parseDate(b['pickupAt']) ?? DateTime(0)));
        final tracked = openRequests.firstOrNull ?? requests.firstOrNull;
        return ListView(padding: EdgeInsets.zero, children: [
          MemberHero(
            tall: true,
            eyebrow: donor.isEmpty ? 'Milk donor' : 'Milk donor · ${donor['donorCode']}',
            title: '${_greeting()}, ${_firstName(auth)}.',
            subtitle: 'Thank you for sharing your milk. Every donation helps a newborn in Pasig City get a stronger start.',
            actions: [
              FilledButton.icon(
                onPressed: () => _go(context, Modules.mySchedule.path),
                icon: const Icon(Icons.volunteer_activism_outlined),
                label: const Text('Donate Milk'),
              ),
              OutlinedButton.icon(
                onPressed: () => _go(context, Modules.donationHistory.path),
                icon: const Icon(Icons.history),
                label: const Text('Donation History'),
              ),
            ],
          ),
          if (donor.isEmpty)
            const MemberSection(
              top: MilkLinkSpacing.lg,
              child: InfoBanner('No donor record is linked to this account yet. Contact the Human Milk Bank.'),
            ),
          MemberSection(
            top: MilkLinkSpacing.xl,
            title: 'Your donor journey',
            subtitle: 'Where you are in the donation process.',
            child: _JourneyStrip(steps: [
              ('Application submitted', app != null || donor.isNotEmpty),
              ('Application approved', donor['verificationStatus'] == 'Verified'),
              ('Screening passed and eligible', eligible),
              ('First donation collected', donations.isNotEmpty),
            ]),
          ),
          if (eligible)
            MemberSection(
              tinted: true,
              title: 'Ready to donate?',
              subtitle: 'Choose how your milk reaches the Human Milk Bank. Staff confirm every request.',
              child: MemberGrid(minWidth: 300, maxColumns: 2, gap: 16, children: [
                _QuickAction(
                  icon: Icons.local_shipping_outlined,
                  title: 'Request hospital pickup',
                  text: 'Our team collects from your home or private location. Recommended for private donors.',
                  onTap: () => _go(context, Modules.mySchedule.path),
                  primary: true,
                ),
                _QuickAction(
                  icon: Icons.storefront_outlined,
                  title: 'Drop off at a collection post',
                  text: 'Bring frozen milk to a Pasig City collection post at a time you choose.',
                  onTap: () => _go(context, Modules.mySchedule.path),
                ),
              ]),
            ),
          MemberSection(
            title: 'Your giving at a glance',
            subtitle: 'Counted from your valid, collected donations.',
            trailing: TextButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
            child: _ImpactBand(stats: [
              (Icons.water_drop_outlined, ml(totals['volumeMl'] ?? 0), 'Total milk donated', Modules.donationHistory.path),
              (Icons.task_alt, '${totals['completed'] ?? 0}', 'Completed donations', Modules.donationHistory.path),
              (Icons.hourglass_top, '${totals['pending'] ?? 0}', 'Being received or screened', Modules.myDonations.path),
              (Icons.event_available_outlined, day(totals['lastCollectionDate']), 'Last donation', Modules.donationHistory.path),
            ]),
          ),
          MemberSection(
            tinted: true,
            title: 'Recent donations',
            trailing: TextButton.icon(
              onPressed: () => _go(context, Modules.donationHistory.path),
              icon: const Icon(Icons.arrow_forward),
              label: const Text('Full history'),
            ),
            child: _TwoColumns(
              main: donations.isEmpty
                  ? _EmptyCard(
                      icon: Icons.water_drop_outlined,
                      message: 'No donations recorded yet. Your first donation will appear here.',
                      action: ('Donate Milk', Modules.mySchedule.path),
                    )
                  : Column(children: [
                      for (final x in donations.take(4))
                        _ActivityCard(
                          icon: Icons.water_drop_outlined,
                          title: '${x['donationCode']} · ${ml(x['totalVolumeMl'])}',
                          subtitle: [
                            day(x['collectionDate']),
                            '${x['collectionOutpost'] ?? mapOf(x['collectionDetails'])['location'] ?? 'Home pickup'}',
                          ].join(' · '),
                          status: donationStageLabels[donationStage(x)]!,
                          onTap: () => _go(context, '${Modules.donationHistory.path}?id=${x['_id']}'),
                        ),
                    ]),
              side: [
                tracked == null
                    ? _InfoCard(
                        icon: Icons.local_shipping_outlined,
                        title: 'Collection requests',
                        lines: const ['No pickup or drop-off is requested yet.'],
                        action: ('Donate Milk', Modules.mySchedule.path),
                      )
                    : _RequestTrackerCard(request: tracked, openCount: openRequests.length),
                _InfoCard(
                  icon: Icons.verified_outlined,
                  title: 'Application and screening',
                  lines: [
                    if (app != null) 'Application: ${statusLabel('${app['status']}')}',
                    if (donor['eligibilityStatus'] != null) 'Eligibility: ${statusLabel('${donor['eligibilityStatus']}')}',
                    if (donor['verificationStatus'] != null) 'Verification: ${donor['verificationStatus']}',
                    if (app == null && donor.isEmpty) 'No application on record.',
                  ],
                  action: ('View details', Modules.screening.path),
                ),
              ],
            ),
          ),
          _EventsSection(auth: auth, events: events, onChanged: reload),
          _NewsSection(news: news),
          _StayConnected(auth: auth, notes: notes, links: [
            (Icons.history, 'Donation history', 'Every donation with its screening progress.', Modules.donationHistory.path),
            (Icons.person_outline, 'My profile', 'Your donor application and screening record.', Modules.myApplication.path),
            (Icons.settings_outlined, 'Account settings', 'Password, contact details and email alerts.', Modules.account.path),
          ]),
          const MemberFooter(),
        ]);
      },
    );
  }
}

// ================================================================ recipient

class MemberRecipientHome extends StatelessWidget {
  const MemberRecipientHome({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final api = auth.api;
    return AsyncBody<List<dynamic>>(
      load: () => Future.wait([
        api.get('/dashboard').then((r) => mapOf(r.data)),
        api.get('/recipients/me').then((r) => mapOf(r.data)).catchError((_) => <String, dynamic>{}),
        _optional(api.get('/requests/mine')),
        _optional(api.get('/notifications', query: {'limit': '4'})),
        api.get('/requests/eligibility').then((r) => mapOf(r.data)).catchError((_) => <String, dynamic>{}),
        _upcomingEvents(api),
      ]),
      builder: (context, data, reload) {
        final d = data[0] as Map<String, dynamic>;
        final rec = data[1] as Map<String, dynamic>;
        final requests = data[2] as List<Map<String, dynamic>>;
        final notes = data[3] as List<Map<String, dynamic>>;
        final elig = data[4] as Map<String, dynamic>;
        final events = data[5] as List<Map<String, dynamic>>;
        final child = mapOf(rec['child']);
        final a = mapOf(rec['assessment']);
        final active = requests.where((r) => !closedRequestStatuses.contains(r['status'])).firstOrNull;
        final stats = mapOf(d['requestStats']);
        final canRequest = active == null && rec['status'] == 'Active';
        return ListView(padding: EdgeInsets.zero, children: [
          MemberHero(
            tall: true,
            eyebrow: rec.isEmpty
                ? 'Recipient family'
                : ['Recipient family', '${rec['recipientCode']}', if (child['name'] != null) 'for ${child['name']}'].join(' · '),
            title: '${_greeting()}, ${_firstName(auth)}.',
            subtitle: 'Request screened donor milk for your child and follow every step until it is ready for you.',
            actions: [
              FilledButton.icon(
                onPressed: canRequest ? () => _go(context, Modules.requestMilk.path) : null,
                icon: const Icon(Icons.add_circle_outline),
                label: const Text('Request Donor Milk'),
              ),
              OutlinedButton.icon(
                onPressed: () => _go(context, Modules.myRequests.path),
                icon: const Icon(Icons.track_changes_outlined),
                label: const Text('Track My Request'),
              ),
            ],
          ),
          if (rec.isEmpty || rec['status'] != 'Active')
            MemberSection(
              top: MilkLinkSpacing.lg,
              child: InfoBanner(rec.isEmpty
                  ? 'No recipient record is linked to this account yet. Contact the Human Milk Bank.'
                  : 'Your registration is ${statusLabel('${rec['status']}').toLowerCase()}. You can request milk once it is active.'),
            ),
          MemberSection(
            top: MilkLinkSpacing.xl,
            title: 'Your journey',
            subtitle: 'Where you are in getting donor milk for your child.',
            child: _JourneyStrip(steps: [
              ('Registration submitted', rec.isNotEmpty),
              ('Registration approved', rec['status'] == 'Active'),
              ('Current milk assessment', mapOf(elig['assessment'])['current'] == true),
              ('Milk request fulfilled', ((stats['fulfilled'] as num?) ?? 0) > 0),
            ]),
          ),
          if (canRequest)
            MemberSection(
              tinted: true,
              title: 'Need donor milk?',
              subtitle: 'Requests are reviewed by the Human Milk Bank. Nothing is approved automatically.',
              child: MemberGrid(minWidth: 300, maxColumns: 2, gap: 16, children: [
                _QuickAction(
                  icon: Icons.add_circle_outline,
                  title: 'Request donor milk',
                  text: elig['sufficient'] == true
                      ? 'Milk is available for your assessed quantity. Your form is prefilled from your assessment.'
                      : 'Milk is limited right now. You can still request and choose to wait.',
                  onTap: () => _go(context, Modules.requestMilk.path),
                  primary: true,
                ),
                _QuickAction(
                  icon: Icons.assignment_turned_in_outlined,
                  title: 'View my assessment',
                  text: a.isEmpty ? 'No assessment yet.' : 'Assessed quantity ${ml(a['assessedQuantityMl'])} until ${day(a['periodEnd'])}.',
                  onTap: () => _go(context, Modules.assessment.path),
                ),
              ]),
            ),
          MemberSection(
            title: 'Your current request',
            subtitle: active == null ? null : 'Follow each step of request ${active['requestNumber']}.',
            trailing: TextButton.icon(onPressed: reload, icon: const Icon(Icons.refresh), label: const Text('Refresh')),
            child: _TwoColumns(
              main: active == null
                  ? _EmptyCard(
                      icon: Icons.assignment_outlined,
                      message: 'You have no open milk request.',
                      action: canRequest ? ('Request Donor Milk', Modules.requestMilk.path) : null,
                    )
                  : MemberCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                        Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            Text('${active['requestNumber']}',
                                style: Theme.of(context).textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                            StatusBadge(requestLabel(active['status'])),
                          ],
                        ),
                        const SizedBox(height: 12),
                        StatLine([
                          ('Type', '${active['requestType']}'),
                          ('Requested', ml(active['requestedQuantityMl'])),
                          ('Approved', ml(active['approvedQuantityMl'])),
                          ('Willing to wait', active['willingToWait'] == true ? 'Yes' : 'No'),
                        ]),
                        if (active['status'] == 'WaitingForMilkAvailability') ...[
                          const SizedBox(height: 12),
                          const InfoBanner('Your request is approved and waiting for milk to become available. You will be notified.'),
                        ],
                        if (active['status'] == 'ForCorrection') ...[
                          const SizedBox(height: 12),
                          const InfoBanner('Staff asked for a correction. Open your request to update and resubmit it.', icon: Icons.edit_note),
                        ],
                        const SizedBox(height: 16),
                        Builder(builder: (context) {
                          final steps = requestTimeline(active);
                          final done = steps.where((s) => s.done).length;
                          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                            Text('Step $done of ${steps.length}', style: Theme.of(context).textTheme.bodySmall),
                            const SizedBox(height: 6),
                            ClipRRect(
                              borderRadius: BorderRadius.circular(6),
                              child: LinearProgressIndicator(
                                value: steps.isEmpty ? 0 : done / steps.length,
                                minHeight: 8,
                                color: MilkLinkColors.primary,
                                backgroundColor: MilkLinkColors.paleBlue,
                                semanticsLabel: 'Request progress: step $done of ${steps.length}',
                              ),
                            ),
                            const SizedBox(height: 16),
                            StatusTimeline(steps),
                          ]);
                        }),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton.icon(
                            onPressed: () => _go(context, Modules.myRequests.path),
                            icon: const Icon(Icons.arrow_forward),
                            label: const Text('Track this request'),
                          ),
                        ),
                      ]),
                    ),
              side: [
                _AvailabilityCard(eligibility: elig, assessment: a),
                _InfoCard(
                  icon: Icons.child_care_outlined,
                  title: child['name'] == null ? 'Your child' : '${child['name']}',
                  lines: [
                    if (child['dateOfBirth'] != null) 'Born ${day(child['dateOfBirth'])}',
                    if (a.isNotEmpty) 'Assessed quantity: ${ml(a['assessedQuantityMl'])} until ${day(a['periodEnd'])}' else 'No assessment yet',
                  ],
                  action: ('Child information', Modules.childInfo.path),
                ),
              ],
            ),
          ),
          MemberSection(
            tinted: true,
            title: 'Request history',
            trailing: TextButton.icon(
              onPressed: () => _go(context, Modules.myRequestHistory.path),
              icon: const Icon(Icons.arrow_forward),
              label: const Text('All requests'),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _ImpactBand(stats: [
                (Icons.assignment_outlined, '${stats['total'] ?? 0}', 'Requests made', Modules.myRequestHistory.path),
                (Icons.pending_actions, '${stats['pending'] ?? 0}', 'Waiting for review', Modules.myRequests.path),
                (Icons.check_circle_outline, '${stats['approved'] ?? 0}', 'Approved', Modules.myRequests.path),
                (Icons.task_alt, '${stats['fulfilled'] ?? 0}', 'Fulfilled', Modules.myRequestHistory.path),
              ]),
              const SizedBox(height: MilkLinkSpacing.lg),
              if (requests.isEmpty)
                const _EmptyCard(icon: Icons.history, message: 'Your past requests will appear here.')
              else
                MemberGrid(minWidth: 320, maxColumns: 2, gap: 16, children: [
                  for (final r in requests.take(4))
                    _ActivityCard(
                      icon: Icons.assignment_outlined,
                      title: '${r['requestNumber']} · ${ml(r['requestedQuantityMl'])}',
                      subtitle: '${r['requestType']} · ${day(r['requestDate'])}',
                      status: requestLabel(r['status']),
                      onTap: () => _go(context, '/app/requests/${r['_id']}'),
                      margin: EdgeInsets.zero,
                    ),
                ]),
            ]),
          ),
          _EventsSection(auth: auth, events: events, onChanged: reload),
          _NewsSection(news: mapOf(d['news'])),
          _StayConnected(auth: auth, notes: notes, links: [
            (Icons.track_changes_outlined, 'Track my request', 'Each step of your open request, with staff remarks.', Modules.myRequests.path),
            (Icons.person_outline, 'My profile', 'Your application, child information and assessment.', Modules.myApplication.path),
            (Icons.settings_outlined, 'Account settings', 'Password, contact details and email alerts.', Modules.account.path),
          ]),
          const MemberFooter(),
        ]);
      },
    );
  }
}

// ================================================================ sections

/// Horizontal milestone strip: numbered circles joined by a line; completed
/// milestones are filled. Wraps to a vertical list on narrow windows.
class _JourneyStrip extends StatelessWidget {
  const _JourneyStrip({required this.steps});
  final List<(String, bool)> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = steps.indexWhere((s) => !s.$2);
    Widget node(int i) {
      final done = steps[i].$2;
      final isCurrent = i == current;
      return Column(mainAxisSize: MainAxisSize.min, children: [
        CircleAvatar(
          radius: 22,
          backgroundColor: done ? MilkLinkColors.success : (isCurrent ? MilkLinkColors.primary : MilkLinkColors.paleBlue),
          child: done
              ? const Icon(Icons.check, color: Colors.white)
              : Text('${i + 1}', style: TextStyle(color: isCurrent ? Colors.white : MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(height: 8),
        Text(steps[i].$1,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: MilkLinkColors.heading,
              fontWeight: isCurrent ? FontWeight.w700 : FontWeight.w500,
            )),
        if (isCurrent) Text('In progress', style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.primary)),
      ]);
    }

    return MemberCard(
      child: LayoutBuilder(builder: (context, c) {
        if (c.maxWidth < 640) {
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (var i = 0; i < steps.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(children: [
                  Icon(steps[i].$2 ? Icons.check_circle : (i == current ? Icons.radio_button_checked : Icons.radio_button_unchecked),
                      color: steps[i].$2 ? MilkLinkColors.success : MilkLinkColors.primary),
                  const SizedBox(width: 12),
                  Expanded(child: Text(steps[i].$1, style: theme.textTheme.bodyLarge)),
                ]),
              ),
          ]);
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (var i = 0; i < steps.length; i++) ...[
            Expanded(child: node(i)),
            if (i < steps.length - 1)
              Container(
                width: 40,
                height: 3,
                margin: const EdgeInsets.only(top: 21),
                color: steps[i].$2 ? MilkLinkColors.success : MilkLinkColors.paleBlue,
              ),
          ],
        ]);
      }),
    );
  }
}

/// Large tappable card for one donation method.
class _QuickAction extends StatelessWidget {
  const _QuickAction({required this.icon, required this.title, required this.text, required this.onTap, this.primary = false});
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback onTap;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      onTap: onTap,
      color: primary ? MilkLinkColors.primary : null,
      child: Row(children: [
        CircleAvatar(
          radius: 28,
          backgroundColor: primary ? Colors.white.withValues(alpha: 0.2) : MilkLinkColors.paleBlue,
          child: Icon(icon, color: primary ? Colors.white : MilkLinkColors.primary, size: 28),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: theme.textTheme.titleMedium?.copyWith(color: primary ? Colors.white : MilkLinkColors.heading, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(text, style: theme.textTheme.bodyMedium?.copyWith(color: primary ? Colors.white.withValues(alpha: 0.9) : null)),
          ]),
        ),
        Icon(Icons.arrow_forward, color: primary ? Colors.white : MilkLinkColors.primary),
      ]),
    );
  }
}

/// The donor's soonest open collection request with its tracking timeline.
class _RequestTrackerCard extends StatelessWidget {
  const _RequestTrackerCard({required this.request, required this.openCount});
  final Map<String, dynamic> request;
  final int openCount;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final s = request;
    final dropOff = collectionMethodOf(s) == 'DropOff';
    return MemberCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(dropOff ? Icons.storefront_outlined : Icons.local_shipping_outlined, color: MilkLinkColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(dropOff ? 'Your drop-off' : 'Your pickup',
                style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          ),
          StatusBadge('${s['status']}'),
        ]),
        const SizedBox(height: 8),
        Text(when(s['pickupAt']), style: theme.textTheme.titleSmall),
        Text(dropOff ? '${s['outpost'] ?? ''}' : '${s['pickupAddress'] ?? ''}', style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
        const SizedBox(height: 12),
        StatusTimeline(collectionRequestTimeline(s)),
        TextButton.icon(
          style: TextButton.styleFrom(padding: EdgeInsets.zero),
          onPressed: () => _go(context, Modules.mySchedule.path),
          icon: const Icon(Icons.arrow_forward, size: 18),
          label: Text(openCount > 1 ? 'All $openCount open requests' : 'Manage requests'),
        ),
      ]),
    );
  }
}

/// Large figures on soft tiles: the visual summary of a home page.
class _ImpactBand extends StatelessWidget {
  const _ImpactBand({required this.stats});
  final List<(IconData, String, String, String)> stats; // icon, value, label, path

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberGrid(minWidth: 220, maxColumns: 4, gap: 16, children: [
      for (final (icon, value, label, path) in stats)
        MemberCard(
          onTap: () => _go(context, path),
          child: Row(children: [
            Container(
              width: 52,
              height: 52,
              decoration: const BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(colors: [MilkLinkColors.secondary, MilkLinkColors.primary]),
              ),
              child: Icon(icon, color: Colors.white),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                Text(label, style: theme.textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
              ]),
            ),
          ]),
        ),
    ]);
  }
}

/// A main column with side cards; the side cards move below on narrow windows.
class _TwoColumns extends StatelessWidget {
  const _TwoColumns({required this.main, required this.side});
  final Widget main;
  final List<Widget> side;

  @override
  Widget build(BuildContext context) {
    final sideColumn = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (var i = 0; i < side.length; i++) ...[if (i > 0) const SizedBox(height: 16), side[i]],
    ]);
    return LayoutBuilder(builder: (context, c) {
      if (c.maxWidth < 860) {
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [main, const SizedBox(height: 16), sideColumn]);
      }
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(flex: 3, child: main),
        const SizedBox(width: 24),
        Expanded(flex: 2, child: sideColumn),
      ]);
    });
  }
}

/// One donation or request as a simple card row.
class _ActivityCard extends StatelessWidget {
  const _ActivityCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.status,
    required this.onTap,
    this.margin = const EdgeInsets.only(bottom: 12),
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final String status;
  final VoidCallback onTap;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: margin,
      child: MemberCard(
        onTap: onTap,
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(children: [
          CircleAvatar(radius: 22, backgroundColor: MilkLinkColors.paleBlue, child: Icon(icon, color: MilkLinkColors.primary)),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(subtitle, style: theme.textTheme.bodySmall, maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
          const SizedBox(width: 12),
          StatusBadge(status),
          const Icon(Icons.chevron_right, color: MilkLinkColors.text),
        ]),
      ),
    );
  }
}

/// A small side card: icon, title, a few lines and one link.
class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.icon, required this.title, required this.lines, this.action});
  final IconData icon;
  final String title;
  final List<String> lines;
  final (String, String)? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(icon, color: MilkLinkColors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Text(title, style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 10),
        for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l)),
        if (action != null)
          TextButton.icon(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => _go(context, action!.$2),
            icon: const Icon(Icons.arrow_forward, size: 18),
            label: Text(action!.$1),
          ),
      ]),
    );
  }
}

class _EmptyCard extends StatelessWidget {
  const _EmptyCard({required this.icon, required this.message, this.action});
  final IconData icon;
  final String message;
  final (String, String)? action;

  @override
  Widget build(BuildContext context) {
    return MemberCard(
      padding: const EdgeInsets.all(MilkLinkSpacing.xl),
      child: Column(children: [
        CircleAvatar(radius: 30, backgroundColor: MilkLinkColors.paleBlue, child: Icon(icon, size: 30, color: MilkLinkColors.primary)),
        const SizedBox(height: 14),
        Text(message, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
        if (action != null) ...[
          const SizedBox(height: 16),
          FilledButton(onPressed: () => _go(context, action!.$2), child: Text(action!.$1)),
        ],
      ]),
    );
  }
}

/// Milk availability for the recipient's assessed need, from `/requests/eligibility`.
class _AvailabilityCard extends StatelessWidget {
  const _AvailabilityCard({required this.eligibility, required this.assessment});
  final Map<String, dynamic> eligibility;
  final Map<String, dynamic> assessment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final known = eligibility.containsKey('sufficient');
    final enough = eligibility['sufficient'] == true;
    final color = !known ? MilkLinkColors.text : (enough ? MilkLinkColors.success : MilkLinkColors.warning);
    return MemberCard(
      color: color.withValues(alpha: 0.06),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Icon(Icons.inventory_2_outlined, color: color),
          const SizedBox(width: 10),
          Text('Milk availability', style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 10),
        Text(
          !known
              ? 'Availability is shown once your assessment is on record.'
              : enough
                  ? 'Donor milk is available for your assessed quantity.'
                  : 'Donor milk is limited right now. You can still request and choose to wait.',
          style: theme.textTheme.bodyMedium,
        ),
        if (assessment.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text('Assessed quantity: ${ml(assessment['assessedQuantityMl'])}', style: theme.textTheme.bodySmall),
        ],
      ]),
    );
  }
}

/// Upcoming events as picture cards with a Register button when slots remain.
class _EventsSection extends StatelessWidget {
  const _EventsSection({required this.auth, required this.events, required this.onChanged});
  final AuthController auth;
  final List<Map<String, dynamic>> events;
  final Future<void> Function() onChanged;

  @override
  Widget build(BuildContext context) {
    return MemberSection(
      title: 'Upcoming events',
      subtitle: 'Join activities of the Human Milk Bank. Register while slots remain.',
      trailing: Wrap(spacing: 8, children: [
        TextButton(onPressed: () => _go(context, Modules.myEvents.path), child: const Text('My Events')),
        TextButton.icon(onPressed: () => _go(context, Modules.events.path), icon: const Icon(Icons.arrow_forward), label: const Text('All events')),
      ]),
      child: events.isEmpty
          ? const _EmptyCard(icon: Icons.event_outlined, message: 'No upcoming events right now. Check back soon.')
          : MemberGrid(children: [
              for (final e in events)
                ContentCard(
                  type: 'events',
                  item: e,
                  onOpen: () => _go(context, '${Modules.events.path}?id=${e['_id']}'),
                  footer: _registerFooter(context, e),
                ),
            ]),
    );
  }

  Widget _registerFooter(BuildContext context, Map<String, dynamic> e) {
    final block = eventRegistrationBlock(e);
    final registered = e['registered'] == true;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      eventRegistrationLine(context, e),
      const SizedBox(height: 10),
      if (registered)
        OutlinedButton(
          onPressed: () async {
            if (await toggleEventRegistration(context, auth.api, e) != null) await onChanged();
          },
          child: const Text('Cancel registration'),
        )
      else
        FilledButton(
          onPressed: block != null
              ? null
              : () async {
                  if (await toggleEventRegistration(context, auth.api, e) != null) await onChanged();
                },
          child: Text(block ?? 'Register'),
        ),
    ]);
  }
}

/// Featured announcements and articles as picture cards.
class _NewsSection extends StatelessWidget {
  const _NewsSection({required this.news});
  final Map<String, dynamic> news;

  @override
  Widget build(BuildContext context) {
    final items = <(String, String, Map<String, dynamic>)>[
      for (final a in asMaps(news['announcements']).take(3)) ('announcements', Modules.announcements.path, a),
      for (final a in asMaps(news['articles']).take(3)) ('articles', Modules.articles.path, a),
    ];
    return MemberSection(
      tinted: true,
      title: 'News and learning',
      subtitle: 'Notices from the Human Milk Bank and articles on breastfeeding and infant care.',
      trailing: Wrap(spacing: 8, children: [
        TextButton(onPressed: () => _go(context, Modules.announcements.path), child: const Text('Announcements')),
        TextButton(onPressed: () => _go(context, Modules.articles.path), child: const Text('Articles')),
      ]),
      child: items.isEmpty
          ? const _EmptyCard(icon: Icons.menu_book_outlined, message: 'Nothing published right now.')
          : MemberGrid(children: [
              for (final (type, path, item) in items)
                ContentCard(
                  type: type,
                  item: item,
                  onOpen: () => _go(context, '$path?id=${item['_id']}'),
                  footer: isNewContent(item) ? const Align(alignment: Alignment.centerLeft, child: StatusBadge('New')) : null,
                ),
            ]),
    );
  }
}

/// Latest notifications beside links to the user's profile and history pages.
class _StayConnected extends StatelessWidget {
  const _StayConnected({required this.auth, required this.notes, required this.links});
  final AuthController auth;
  final List<Map<String, dynamic>> notes;
  final List<(IconData, String, String, String)> links; // icon, title, text, path

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MemberSection(
      title: 'Stay connected',
      child: _TwoColumns(
        main: MemberCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              const Icon(Icons.notifications_outlined, color: MilkLinkColors.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Latest notifications',
                    style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
              ),
              TextButton(onPressed: () => _go(context, Modules.notifications.path), child: const Text('View all')),
            ]),
            const SizedBox(height: 8),
            if (notes.isEmpty)
              const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('You are all caught up.'))
            else
              for (final n in notes)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(n['readAt'] == null ? Icons.circle : Icons.circle_outlined, size: 12, color: MilkLinkColors.primary),
                  title: Text('${n['title'] ?? ''}', style: n['readAt'] == null ? const TextStyle(fontWeight: FontWeight.w600) : null),
                  subtitle: Text('${n['body'] ?? ''}\n${when(n['createdAt'])}', maxLines: 3, overflow: TextOverflow.ellipsis),
                  isThreeLine: true,
                  onTap: () {
                    final path = notificationRoute(n, user: auth.user);
                    if (path != null) _go(context, path);
                  },
                ),
          ]),
        ),
        side: [
          for (final (icon, title, text, path) in links)
            MemberCard(
              onTap: () => _go(context, path),
              padding: const EdgeInsets.all(20),
              child: Row(children: [
                CircleAvatar(radius: 22, backgroundColor: MilkLinkColors.paleBlue, child: Icon(icon, color: MilkLinkColors.primary)),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(title, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w600)),
                    Text(text, style: theme.textTheme.bodySmall),
                  ]),
                ),
                const Icon(Icons.chevron_right),
              ]),
            ),
        ],
      ),
    );
  }
}
