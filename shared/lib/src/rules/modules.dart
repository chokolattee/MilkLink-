import 'package:flutter/material.dart';

import '../auth/app_user.dart';

/// One feature area of MilkLink. Both apps build their navigation from this
/// catalogue, so names, icons and permission rules are identical on mobile and
/// website even though each places them differently.
class MilkModule {
  const MilkModule(this.key, this.path, this.label, this.icon, {this.visible, this.platform = ModulePlatform.both});
  final String key;
  final String path;
  final String label;
  final IconData icon;
  final bool Function(AppUser user)? visible;

  /// Some modules exist on one platform only (offline sync on mobile, site settings on the website).
  final ModulePlatform platform;

  bool visibleTo(AppUser user) => visible == null || visible!(user);
}

enum ModulePlatform { both, mobile, website }

/// Staff and admin modules: visible only with module access (see
/// permissions.dart). SuperAdmin sees all; donors and recipients none.
bool Function(AppUser) _mod(String key) => (u) => u.hasModule(key);
// Linked profiles decide donor/recipient modules, not the role name.
bool _donor(AppUser u) => u.isDonor;
bool _recipient(AppUser u) => u.isRecipient;
bool _member(AppUser u) => u.isDonor || u.isRecipient;

/// Keys are stable identifiers used by each platform's navigation configuration.
class Modules {
  Modules._();

  // Donors and recipients always have a dashboard; staff and admin accounts need the Dashboard module.
  static final home = MilkModule('home', '/app/home', 'Dashboard', Icons.dashboard_outlined,
      visible: (u) => !u.isStaffAccount || u.hasModule('home'));
  static final myApplication = MilkModule('my-application', '/app/my-application', 'My Application', Icons.description_outlined,
      visible: (u) => _donor(u) || _recipient(u));
  static final myDonations = MilkModule('my-donations', '/app/my-donations', 'My Donations', Icons.water_drop_outlined, visible: _donor);
  static final myRequests = MilkModule('my-requests', '/app/my-requests', 'Track My Request', Icons.track_changes_outlined,
      visible: _recipient);
  static final schedules = MilkModule('schedules', '/app/schedules', 'Collection Schedules', Icons.event_note_outlined,
      visible: _mod('schedules'));
  static final donations = MilkModule('donations', '/app/donations', 'Donations', Icons.inventory_2_outlined, visible: _mod('donations'));
  static final requests = MilkModule('requests', '/app/requests', 'Milk Requests', Icons.assignment_outlined, visible: _mod('requests'));
  static final batches = MilkModule('batches', '/app/batches', 'Milk Batches', Icons.science_outlined, visible: _mod('batches'));
  static final storage = MilkModule('storage', '/app/storage', 'Inventory and Storage', Icons.kitchen_outlined, visible: _mod('storage'));
  // Storage facilities belong to the Inventory and Storage module; adding and editing need its create/edit actions.
  static final storageUnits = MilkModule('storage-units', '/app/storage-units', 'Storage Facilities', Icons.ac_unit,
      visible: _mod('storage'), platform: _web);
  static final donorApplications = MilkModule('donor-applications', '/app/applications/donor', 'Donor Applications',
      Icons.volunteer_activism_outlined, visible: _mod('donor-applications'));
  static final recipientApplications = MilkModule('recipient-applications', '/app/applications/recipient', 'Recipient Applications',
      Icons.child_care_outlined, visible: _mod('recipient-applications'));
  static final accounts = MilkModule('accounts', '/app/accounts', 'Account Distribution', Icons.key_outlined,
      visible: _mod('accounts'), platform: _web);
  static final users = MilkModule('users', '/app/users', 'User Management', Icons.manage_accounts_outlined, visible: _mod('users'), platform: _web);
  static final reports = MilkModule('reports', '/app/reports', 'Reports', Icons.bar_chart_outlined, visible: _mod('reports'), platform: _web);
  static const news = MilkModule('news', '/app/news', 'News and Events', Icons.campaign_outlined);
  // Donor and recipient portals list each content type on its own page.
  // Staff keep the combined News and Events page.
  static final announcements = MilkModule('announcements', '/app/announcements', 'Announcements', Icons.campaign_outlined, visible: _member);
  static final articles = MilkModule('articles', '/app/articles', 'Articles', Icons.menu_book_outlined, visible: _member);
  static final events = MilkModule('events', '/app/events', 'Events', Icons.event_outlined, visible: _member);
  static final myEvents = MilkModule('my-events', '/app/my-events', 'My Events', Icons.event_available_outlined, visible: _member);
  static final content = MilkModule('content', '/app/content', 'Content Management', Icons.edit_note, visible: _mod('content'), platform: _web);
  // Donors and recipients always; staff and admin accounts need the Notifications module.
  static final notifications = MilkModule('notifications', '/app/notifications', 'Notifications', Icons.notifications_outlined,
      visible: (u) => !u.isStaffAccount || u.hasModule('notifications'));
  static const sync = MilkModule('sync', '/app/sync', 'Offline Sync', Icons.cloud_sync_outlined, platform: ModulePlatform.mobile);
  static const account = MilkModule('account', '/app/account', 'Account Settings', Icons.settings_outlined);
  // Mobile hubs (UI-4): donors and recipients reach secondary pages from Profile,
  // staff and admins from More. Both list the same catalogue, grouped by section.
  static const profile = MilkModule('profile', '/app/profile', 'Profile', Icons.person_outline, platform: ModulePlatform.mobile);
  static const more = MilkModule('more', '/app/more', 'More', Icons.menu, platform: ModulePlatform.mobile);
  // Mobile admin tab (UI-5b): applications, batches awaiting final approval and requests in one list.
  // Shown to admin accounts that can decide at least one kind of approval.
  static final approvals = MilkModule('approvals', '/app/approvals', 'Approvals', Icons.approval_outlined,
      visible: (u) =>
          u.isAdmin &&
          u.can(['donor-applications:approve', 'recipient-applications:approve', 'batches:approve', 'dispensing:assign']),
      platform: ModulePlatform.mobile);
  static final siteSettings = MilkModule('site-settings', '/app/site-settings', 'System Settings', Icons.tune,
      visible: _mod('site-settings'), platform: ModulePlatform.website);
  // Report Access Management: SuperAdmin assigns reports and report actions to Staff and Admin accounts.
  static final reportAccess = MilkModule('report-access', '/app/report-access', 'Report Access', Icons.assignment_ind_outlined,
      visible: (u) => u.role == 'SuperAdmin', platform: ModulePlatform.website);

  // ---- UI-3 modules. Those still marked website-only get their mobile screens in UI-5b. ----
  static const _web = ModulePlatform.website;

  // Donor (mobile screens added in UI-5a)
  static final screening = MilkModule('screening', '/app/screening', 'Eligibility and Screening', Icons.verified_user_outlined,
      visible: _donor);
  // Donate Milk: instructions, collection locations and the pickup request workflow.
  static final mySchedule = MilkModule('my-schedule', '/app/my-schedule', 'Donate Milk', Icons.volunteer_activism_outlined,
      visible: _donor);
  static final donationHistory = MilkModule('donation-history', '/app/my-donations/history', 'Donation History', Icons.history,
      visible: _donor);

  // Recipient (mobile screens added in UI-5a)
  static final childInfo = MilkModule('child', '/app/child', 'Child Information', Icons.child_friendly_outlined,
      visible: _recipient);
  static final assessment = MilkModule('assessment', '/app/assessment', 'Assessment', Icons.assignment_turned_in_outlined,
      visible: _recipient);
  static final requestMilk = MilkModule('request-milk', '/app/request-milk', 'Request Donor Milk', Icons.add_circle_outline,
      visible: _recipient);
  static final myRequestHistory = MilkModule('my-request-history', '/app/my-requests/history', 'Request History', Icons.history,
      visible: _recipient);

  // Staff and admin records
  static final recipients = MilkModule('recipients', '/app/recipients', 'Recipient Management', Icons.family_restroom_outlined,
      visible: _mod('recipients'));
  static final donors = MilkModule('donors', '/app/donors', 'Donor Management', Icons.volunteer_activism, visible: _mod('donors'));
  static final requestHistory = MilkModule('request-history', '/app/request-history', 'Request History', Icons.history,
      visible: _mod('request-history'));
  // Mobile screens added in UI-5b-2. Laboratory and pasteurization are views of Milk Batches.
  static final laboratory = MilkModule('laboratory', '/app/laboratory', 'Laboratory Records', Icons.biotech_outlined,
      visible: (u) => u.canDo('batches', 'review'));
  static final pasteurization = MilkModule('pasteurization', '/app/pasteurization', 'Pasteurization', Icons.local_fire_department_outlined,
      visible: (u) => u.can(['batches:create', 'batches:edit']));
  static final dispensing = MilkModule('dispensing', '/app/dispensing', 'Dispensing and Distribution', Icons.local_shipping_outlined,
      visible: _mod('dispensing'));
  // Staff Management is the staff-only view of User Management.
  static final staff = MilkModule('staff', '/app/staff', 'Staff Management', Icons.badge_outlined, visible: _mod('users'), platform: _web);
  static final outposts = MilkModule('outposts', '/app/outposts', 'Outposts', Icons.place_outlined, visible: _mod('outposts'), platform: _web);
  static final auditLogs = MilkModule('audit-logs', '/app/audit-logs', 'Audit Logs', Icons.fact_check_outlined,
      visible: _mod('audit-logs'), platform: _web);

  static final all = <MilkModule>[
    home, myApplication, myDonations, myRequests, schedules, donations, requests, batches, storage, storageUnits,
    donorApplications, recipientApplications, accounts, users, reports, news, announcements, articles, events, myEvents,
    content, notifications, sync, account,
    profile, more, approvals, siteSettings, reportAccess,
    screening, mySchedule, donationHistory, childInfo, assessment, requestMilk, myRequestHistory,
    recipients, donors, requestHistory, laboratory, pasteurization, dispensing, staff, outposts, auditLogs,
  ];

  /// Modules that exist on the given platform.
  static List<MilkModule> forPlatform(ModulePlatform p) =>
      all.where((m) => m.platform == ModulePlatform.both || m.platform == p).toList();

  static MilkModule? byKey(String key) => all.where((m) => m.key == key).firstOrNull;

  /// The module whose path best matches a location (longest prefix wins).
  static MilkModule? forLocation(String location) {
    MilkModule? best;
    for (final m in all) {
      if ((location == m.path || location.startsWith('${m.path}/')) && (best == null || m.path.length > best.path.length)) best = m;
    }
    return best;
  }
}

/// Which portal a user belongs to. Drives navigation layout on both platforms.
enum Portal { donor, recipient, staff, specializedStaff, admin }

/// Modules of general (front-desk) staff work. Holding any other staff module
/// makes a Staff account "specialized" (laboratory, storage, pasteurization...).
const generalStaffModules = [
  'home', 'notifications', 'account', 'reports',
  'donors', 'donor-applications', 'recipients', 'recipient-applications', 'accounts', 'requests', 'request-history',
];

Portal portalOf(AppUser u) {
  if (u.isAdmin) return Portal.admin;
  if (u.isDonor) return Portal.donor;
  if (u.isRecipient) return Portal.recipient;
  final specialized = u.permissions.any((p) => !p.contains(':') && !generalStaffModules.contains(p));
  return specialized ? Portal.specializedStaff : Portal.staff;
}
