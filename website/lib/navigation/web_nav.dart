import 'package:milklink_shared/milklink_shared.dart';

/// One labelled group in the website sidebar.
class NavGroup {
  const NavGroup(this.title, this.modules);
  final String title;
  final List<MilkModule> modules;
}

/// Sidebar groups for one user. Modules the user cannot open are dropped,
/// and so are groups left empty. Offline sync is a mobile feature and is not listed.
List<NavGroup> webNav(AppUser user) {
  final List<NavGroup> groups;
  switch (portalOf(user)) {
    // Donor and recipient portals lead with their own work, then shared
    // information pages, then the profile record and account.
    case Portal.donor:
      groups = [
        NavGroup('Overview', [Modules.home]),
        NavGroup('Donations', [Modules.mySchedule, Modules.donationHistory, Modules.myDonations]),
        NavGroup('Information', [Modules.events, Modules.myEvents, Modules.announcements, Modules.articles]),
        NavGroup('Profile', [Modules.myApplication, Modules.screening]),
        NavGroup('Account', [Modules.notifications, Modules.account]),
      ];
    case Portal.recipient:
      groups = [
        NavGroup('Overview', [Modules.home]),
        NavGroup('Milk Requests', [Modules.requestMilk, Modules.myRequests, Modules.myRequestHistory]),
        NavGroup('Information', [Modules.events, Modules.myEvents, Modules.announcements, Modules.articles]),
        NavGroup('Profile', [Modules.myApplication, Modules.childInfo, Modules.assessment]),
        NavGroup('Account', [Modules.notifications, Modules.account]),
      ];
    case Portal.staff:
    case Portal.specializedStaff:
      groups = [
        // Every module a Staff account can be assigned appears here once it is
        // assigned (Content Management, Outposts and Audit Logs included).
        NavGroup('Overview', [Modules.home, Modules.reports, Modules.auditLogs]),
        NavGroup('Recipients', [Modules.recipients, Modules.recipientApplications, Modules.accounts]),
        NavGroup('Donors', [Modules.donors, Modules.donorApplications]),
        NavGroup('Requests', [Modules.requests, Modules.requestHistory]),
        NavGroup('Collection', [Modules.schedules, Modules.donations]),
        NavGroup('Laboratory and Processing', [Modules.batches, Modules.laboratory, Modules.pasteurization]),
        NavGroup('Storage', [Modules.storage, Modules.storageUnits]),
        NavGroup('Distribution', [Modules.dispensing]),
        NavGroup('Facilities', [Modules.outposts]),
        NavGroup('Information', [Modules.news, Modules.content]),
        NavGroup('Account', [Modules.notifications, Modules.account]),
      ];
    // Admins see each feature once: Staff Management, Laboratory Records,
    // Pasteurization, Storage Facilities and News and Events are filtered or
    // read-only views of User Management, Milk Batches, Inventory and Storage
    // and Content Management. Their routes stay for staff and old links.
    case Portal.admin:
      groups = [
        NavGroup('Overview', [Modules.home, Modules.reports, Modules.auditLogs]),
        NavGroup('People', [
          Modules.users, Modules.accounts, Modules.donors, Modules.donorApplications, Modules.recipients, Modules.recipientApplications,
        ]),
        NavGroup('Operations', [Modules.schedules, Modules.donations, Modules.storage, Modules.batches]),
        NavGroup('Distribution', [Modules.requests, Modules.dispensing, Modules.requestHistory]),
        NavGroup('Facilities', [Modules.outposts]),
        NavGroup('Content', [Modules.content]),
        NavGroup('System', [Modules.siteSettings, Modules.reportAccess, Modules.notifications, Modules.account]),
      ];
  }
  return [
    for (final g in groups)
      if (g.modules.any((m) => m.visibleTo(user))) NavGroup(g.title, g.modules.where((m) => m.visibleTo(user)).toList()),
  ];
}

/// One link in the donor/recipient website header. A link with several
/// modules opens a dropdown.
class HeaderLink {
  const HeaderLink(this.label, this.modules);
  final String label;
  final List<MilkModule> modules;
}

/// Header links of the donor and recipient website, in landing page order:
/// Home, the user's own work, then Events, Announcements and Articles.
/// Built from [webNav], so role access is the same as the sidebar's.
List<HeaderLink> memberHeaderLinks(AppUser user) {
  final groups = webNav(user);
  final visible = {for (final g in groups) ...g.modules};
  List<MilkModule> only(List<MilkModule> ms) => ms.where(visible.contains).toList();
  final work = groups.where((g) => g.title == 'Donations' || g.title == 'Milk Requests').firstOrNull;
  return [
    HeaderLink('Home', only([Modules.home])),
    if (work != null) HeaderLink(work.title, work.modules),
    HeaderLink('Events', only([Modules.events, Modules.myEvents])),
    HeaderLink('Announcements', only([Modules.announcements])),
    HeaderLink('Articles', only([Modules.articles])),
  ].where((l) => l.modules.isNotEmpty).toList();
}

/// Profile menu entries of the donor and recipient website: profile records,
/// then notifications and account settings.
List<MilkModule> memberProfileLinks(AppUser user) => [
      for (final g in webNav(user))
        if (g.title == 'Profile' || g.title == 'Account') ...g.modules,
    ];

/// Group title for a module, for the breadcrumb.
String? groupOf(List<NavGroup> groups, MilkModule? module) =>
    module == null ? null : groups.where((g) => g.modules.contains(module)).firstOrNull?.title;
