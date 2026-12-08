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
    case Portal.donor:
      groups = [
        const NavGroup('Overview', [Modules.home]),
        NavGroup('My Record', [Modules.myApplication, Modules.screening]),
        NavGroup('Donations', [Modules.mySchedule, Modules.myDonations, Modules.donationHistory]),
        const NavGroup('Information', [Modules.news]),
        const NavGroup('Account', [Modules.notifications, Modules.account]),
      ];
    case Portal.recipient:
      groups = [
        const NavGroup('Overview', [Modules.home]),
        NavGroup('My Record', [Modules.myApplication, Modules.childInfo, Modules.assessment]),
        NavGroup('Milk', [Modules.requestMilk, Modules.myRequests, Modules.myRequestHistory]),
        const NavGroup('Information', [Modules.news]),
        const NavGroup('Account', [Modules.notifications, Modules.account]),
      ];
    case Portal.staff:
    case Portal.specializedStaff:
      groups = [
        NavGroup('Overview', [Modules.home, Modules.reports]),
        NavGroup('Recipients', [Modules.recipients, Modules.recipientApplications, Modules.accounts]),
        NavGroup('Donors', [Modules.donors, Modules.donorApplications]),
        NavGroup('Requests', [Modules.requests, Modules.requestHistory]),
        NavGroup('Collection', [Modules.schedules, Modules.donations]),
        NavGroup('Laboratory and Processing', [Modules.batches, Modules.laboratory, Modules.pasteurization]),
        NavGroup('Storage', [Modules.storage, Modules.transfers]),
        NavGroup('Distribution', [Modules.dispensing, Modules.deliveries]),
        const NavGroup('Information', [Modules.news]),
        const NavGroup('Account', [Modules.notifications, Modules.account]),
      ];
    case Portal.admin:
      groups = [
        NavGroup('Overview', [Modules.home, Modules.reports, Modules.auditLogs]),
        NavGroup('People', [
          Modules.users, Modules.staff, Modules.accounts, Modules.donors, Modules.donorApplications, Modules.recipients, Modules.recipientApplications,
        ]),
        NavGroup('Operations', [Modules.donations, Modules.schedules, Modules.batches, Modules.laboratory, Modules.pasteurization, Modules.storage, Modules.transfers]),
        NavGroup('Distribution', [Modules.requests, Modules.dispensing, Modules.requestHistory]),
        NavGroup('Facilities', [Modules.storageUnits, Modules.outposts]),
        NavGroup('Content', [Modules.content, Modules.news]),
        NavGroup('System', [Modules.siteSettings, Modules.notifications, Modules.account]),
      ];
  }
  return [
    for (final g in groups)
      if (g.modules.any((m) => m.visibleTo(user))) NavGroup(g.title, g.modules.where((m) => m.visibleTo(user)).toList()),
  ];
}

/// Group title for a module, for the breadcrumb.
String? groupOf(List<NavGroup> groups, MilkModule? module) =>
    module == null ? null : groups.where((g) => g.modules.contains(module)).firstOrNull?.title;
