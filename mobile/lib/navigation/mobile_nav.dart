import 'package:milklink_shared/milklink_shared.dart';

/// Mobile navigation for one user: at most five bottom tabs. The last tab is
/// the hub (Profile for donors and recipients, More for staff and admins) that
/// lists every other page the user may open, grouped by section.
class MobileNav {
  const MobileNav(this.tabs, this.hub, this.sections);
  final List<MilkModule> tabs;

  /// The hub tab ([Modules.profile] or [Modules.more]); always the last tab.
  final MilkModule hub;

  /// Pages listed on the hub, grouped. Never repeats a tab.
  final List<MobileSection> sections;

  List<MilkModule> get hubModules => [for (final s in sections) ...s.modules];
}

class MobileSection {
  const MobileSection(this.title, this.modules);
  final String title;
  final List<MilkModule> modules;
}

const maxTabs = 5;

/// Short tab labels. Screen titles keep the full module names.
const mobileTabLabels = {
  'home': 'Home',
  'my-donations': 'Donations',
  'my-schedule': 'Donate',
  'donation-history': 'History',
  'my-requests': 'Track',
  'request-milk': 'Request',
  'my-request-history': 'History',
  'events': 'Events',
  'news': 'Learn',
  'profile': 'Profile',
  'more': 'More',
  'approvals': 'Approvals',
  'notifications': 'Alerts',
  'requests': 'Requests',
  'recipients': 'Recipients',
  'recipient-applications': 'Recipients',
  'donations': 'Collect',
  'storage': 'Inventory',
  'batches': 'Batches',
  'laboratory': 'Lab',
  'schedules': 'Schedules',
  'deliveries': 'Deliveries',
};

/// The tab drawn as the prominent centre action (Request Milk for recipients).
const centreActionKeys = {'request-milk'};

/// A tab slot: the first candidate that exists on mobile and that the user may
/// open fills it. Candidates still website-only (until their UI-5 screen exists)
/// are skipped, so a slot never points at a page the app cannot show.
typedef _Slot = List<MilkModule>;

bool _onMobile(MilkModule m) => m.platform != ModulePlatform.website;

/// Specialized staff get tabs for their own work, chosen by the permissions
/// they actually hold (not by what they can merely view).
final _specializedSlots = <(List<String>, _Slot)>[
  (['collection.manage'], [Modules.donations]),
  (['laboratory.manage'], [Modules.laboratory, Modules.batches]),
  (['pasteurization.manage'], [Modules.pasteurization, Modules.batches]),
  (['storage.manage', 'inventory.manage'], [Modules.storage]),
  (['delivery.manage'], [Modules.deliveries, Modules.requests]),
  (['collection.manage'], [Modules.schedules]),
];

List<_Slot> _slotsFor(AppUser user) {
  switch (portalOf(user)) {
    // Donors: donate and history up front. Recipients: track, request (centre) and history.
    case Portal.donor:
      return [
        [Modules.home],
        [Modules.mySchedule],
        [Modules.donationHistory],
        [Modules.events],
      ];
    case Portal.recipient:
      return [
        [Modules.home],
        [Modules.myRequests],
        [Modules.requestMilk],
        [Modules.myRequestHistory],
      ];
    case Portal.staff:
      return [
        [Modules.home],
        [Modules.recipients, Modules.recipientApplications],
        [Modules.requests],
        [Modules.notifications],
      ];
    case Portal.specializedStaff:
      final own = <_Slot>[
        for (final (perms, slot) in _specializedSlots)
          if (perms.any(user.permissions.contains)) slot,
      ];
      return [
        [Modules.home],
        ...own,
        [Modules.notifications],
      ];
    case Portal.admin:
      // Home Â· Approvals Â· Inventory Â· Alerts Â· More (milk requests are listed on More).
      return [
        [Modules.home],
        [Modules.approvals],
        [Modules.storage],
        [Modules.notifications],
      ];
  }
}

/// Section of each module on the hub page. Unlisted modules go to "Other".
const _sectionOf = {
  'my-application': 'My Record',
  'screening': 'My Record',
  'child': 'My Record',
  'assessment': 'My Record',
  'my-donations': 'Donations',
  'my-schedule': 'Donations',
  'donation-history': 'Donations',
  'my-requests': 'Milk Requests',
  'request-milk': 'Milk Requests',
  'my-request-history': 'Milk Requests',
  'recipients': 'Records',
  'recipient-applications': 'Records',
  'donors': 'Records',
  'donor-applications': 'Records',
  'accounts': 'Records',
  'requests': 'Requests and Distribution',
  'request-history': 'Requests and Distribution',
  'dispensing': 'Requests and Distribution',
  'deliveries': 'Requests and Distribution',
  'schedules': 'Collection',
  'donations': 'Collection',
  'batches': 'Laboratory and Processing',
  'laboratory': 'Laboratory and Processing',
  'pasteurization': 'Laboratory and Processing',
  'storage': 'Storage',
  'transfers': 'Storage',
  'storage-units': 'Storage',
  'reports': 'Administration',
  'users': 'Administration',
  'staff': 'Administration',
  'outposts': 'Administration',
  'audit-logs': 'Administration',
  'content': 'Administration',
  'news': 'Information',
  'events': 'Information',
  'my-events': 'Information',
  'announcements': 'Information',
  'articles': 'Information',
  'notifications': 'Account',
  'sync': 'Account',
  'account': 'Account',
};

const _sectionOrder = [
  'My Record', 'Donations', 'Milk Requests', 'Records', 'Requests and Distribution', 'Collection',
  'Laboratory and Processing', 'Storage', 'Administration', 'Information', 'Other', 'Account',
];

MobileNav mobileNav(AppUser user) {
  final hub = user.isStaff || user.isAdmin ? Modules.more : Modules.profile;
  final tabs = <MilkModule>[];
  for (final slot in _slotsFor(user)) {
    if (tabs.length >= maxTabs - 1) break;
    final pick = slot.where((m) => _onMobile(m) && m.visibleTo(user) && !tabs.contains(m)).firstOrNull;
    if (pick != null) tabs.add(pick);
  }
  tabs.add(hub);

  // Donors and recipients read Events, Announcements and Articles on their own
  // screens, so the combined staff News page is not listed for them.
  final member = user.isDonor || user.isRecipient;
  final rest = Modules.forPlatform(ModulePlatform.mobile)
      .where((m) => m.visibleTo(user) && !tabs.contains(m) && m != Modules.profile && m != Modules.more && !(member && m == Modules.news))
      .toList();
  final grouped = <String, List<MilkModule>>{};
  for (final m in rest) {
    grouped.putIfAbsent(_sectionOf[m.key] ?? 'Other', () => []).add(m);
  }
  final sections = [
    for (final title in _sectionOrder)
      if (grouped[title]?.isNotEmpty == true) MobileSection(title, grouped[title]!),
  ];
  return MobileNav(tabs, hub, sections);
}
