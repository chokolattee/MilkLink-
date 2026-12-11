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

bool _staffWith(AppUser u, List<String> p) => u.can(p);
// Linked profiles decide donor/recipient modules, not the role name.
bool _donor(AppUser u) => u.isDonor;
bool _recipient(AppUser u) => u.isRecipient;
bool _member(AppUser u) => u.isDonor || u.isRecipient;

/// Keys are stable identifiers used by each platform's navigation configuration.
class Modules {
  Modules._();

  static const home = MilkModule('home', '/app/home', 'Dashboard', Icons.dashboard_outlined);
  static final myApplication = MilkModule('my-application', '/app/my-application', 'My Application', Icons.description_outlined,
      visible: (u) => _donor(u) || _recipient(u));
  static final myDonations = MilkModule('my-donations', '/app/my-donations', 'My Donations', Icons.water_drop_outlined, visible: _donor);
  static final myRequests = MilkModule('my-requests', '/app/my-requests', 'Track My Request', Icons.track_changes_outlined,
      visible: _recipient);
  static final schedules = MilkModule('schedules', '/app/schedules', 'Collection Schedules', Icons.event_note_outlined,
      visible: (u) => _staffWith(u, ['collection.manage']));
  static final donations = MilkModule('donations', '/app/donations', 'Donations', Icons.inventory_2_outlined,
      visible: (u) => _staffWith(u, ['collection.manage', 'storage.manage', 'laboratory.manage', 'donors.manage']));
  static final requests = MilkModule('requests', '/app/requests', 'Milk Requests', Icons.assignment_outlined,
      visible: (u) => _staffWith(u, ['requests.manage', 'inventory.manage', 'delivery.manage']));
  static final batches = MilkModule('batches', '/app/batches', 'Milk Batches', Icons.science_outlined,
      visible: (u) => _staffWith(u, ['pasteurization.manage', 'laboratory.manage', 'inventory.manage', 'storage.manage']));
  static final storage = MilkModule('storage', '/app/storage', 'Inventory and Storage', Icons.kitchen_outlined,
      visible: (u) => _staffWith(u, ['storage.manage', 'inventory.manage', 'collection.manage', 'laboratory.manage', 'pasteurization.manage']));
  static final storageUnits = MilkModule('storage-units', '/app/storage-units', 'Storage Facilities', Icons.ac_unit, visible: (u) => u.isAdmin, platform: _web);
  static final donorApplications = MilkModule('donor-applications', '/app/applications/donor', 'Donor Applications',
      Icons.volunteer_activism_outlined, visible: (u) => _staffWith(u, ['donors.manage']));
  static final recipientApplications = MilkModule('recipient-applications', '/app/applications/recipient', 'Recipient Applications',
      Icons.child_care_outlined, visible: (u) => _staffWith(u, ['recipients.manage']));
  static final accounts = MilkModule('accounts', '/app/accounts', 'Account Distribution', Icons.key_outlined,
      visible: (u) => _staffWith(u, ['donors.manage', 'recipients.manage']), platform: _web);
  static final users = MilkModule('users', '/app/users', 'User Management', Icons.manage_accounts_outlined, visible: (u) => u.isAdmin, platform: _web);
  static final reports = MilkModule('reports', '/app/reports', 'Reports', Icons.bar_chart_outlined,
      visible: (u) => u.isAdmin || (u.isStaff && u.permissions.isNotEmpty), platform: _web);
  static const news = MilkModule('news', '/app/news', 'News and Events', Icons.campaign_outlined);
  // Donor and recipient portals list each content type on its own page.
  // Staff keep the combined News and Events page.
  static final announcements = MilkModule('announcements', '/app/announcements', 'Announcements', Icons.campaign_outlined, visible: _member);
  static final articles = MilkModule('articles', '/app/articles', 'Articles', Icons.menu_book_outlined, visible: _member);
  static final events = MilkModule('events', '/app/events', 'Events', Icons.event_outlined, visible: _member);
  static final myEvents = MilkModule('my-events', '/app/my-events', 'My Events', Icons.event_available_outlined, visible: _member);
  static final content = MilkModule('content', '/app/content', 'Content Management', Icons.edit_note,
      visible: (u) => _staffWith(u, ['content.manage']), platform: _web);
  static const notifications = MilkModule('notifications', '/app/notifications', 'Notifications', Icons.notifications_outlined);
  static const sync = MilkModule('sync', '/app/sync', 'Offline Sync', Icons.cloud_sync_outlined, platform: ModulePlatform.mobile);
  static const account = MilkModule('account', '/app/account', 'Account Settings', Icons.settings_outlined);
  // Mobile hubs (UI-4): donors and recipients reach secondary pages from Profile,
  // staff and admins from More. Both list the same catalogue, grouped by section.
  static const profile = MilkModule('profile', '/app/profile', 'Profile', Icons.person_outline, platform: ModulePlatform.mobile);
  static const more = MilkModule('more', '/app/more', 'More', Icons.menu, platform: ModulePlatform.mobile);
  // Mobile admin tab (UI-5b): applications, batches awaiting final approval and requests in one list.
  static final approvals = MilkModule('approvals', '/app/approvals', 'Approvals', Icons.approval_outlined,
      visible: (u) => u.isAdmin, platform: ModulePlatform.mobile);
  static final siteSettings = MilkModule('site-settings', '/app/site-settings', 'System Settings', Icons.tune,
      visible: (u) => u.isAdmin, platform: ModulePlatform.website);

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
      visible: (u) => _staffWith(u, ['recipients.manage', 'requests.manage']));
  static final donors = MilkModule('donors', '/app/donors', 'Donor Management', Icons.volunteer_activism,
      visible: (u) => _staffWith(u, ['donors.manage']), platform: _web);
  static final requestHistory = MilkModule('request-history', '/app/request-history', 'Request History', Icons.history,
      visible: (u) => _staffWith(u, ['requests.manage', 'inventory.manage', 'delivery.manage']));
  // Mobile screens added in UI-5b-2.
  static final laboratory = MilkModule('laboratory', '/app/laboratory', 'Laboratory Records', Icons.biotech_outlined,
      visible: (u) => _staffWith(u, ['laboratory.manage']));
  static final pasteurization = MilkModule('pasteurization', '/app/pasteurization', 'Pasteurization', Icons.local_fire_department_outlined,
      visible: (u) => _staffWith(u, ['pasteurization.manage']));
  static final transfers = MilkModule('transfers', '/app/transfers', 'Storage Transfers', Icons.swap_horiz,
      visible: (u) => _staffWith(u, ['storage.manage']));
  static final dispensing = MilkModule('dispensing', '/app/dispensing', 'Dispensing and Distribution', Icons.local_shipping_outlined,
      visible: (u) => _staffWith(u, ['inventory.manage', 'delivery.manage']));
  static final deliveries = MilkModule('deliveries', '/app/deliveries', 'My Deliveries', Icons.delivery_dining_outlined,
      visible: (u) => u.isStaff && u.permissions.contains('delivery.manage'));
  static final staff = MilkModule('staff', '/app/staff', 'Staff Management', Icons.badge_outlined, visible: (u) => u.isAdmin, platform: _web);
  static final outposts = MilkModule('outposts', '/app/outposts', 'Outposts', Icons.place_outlined, visible: (u) => u.isAdmin, platform: _web);
  static final auditLogs = MilkModule('audit-logs', '/app/audit-logs', 'Audit Logs', Icons.fact_check_outlined,
      visible: (u) => u.isAdmin, platform: _web);

  static final all = <MilkModule>[
    home, myApplication, myDonations, myRequests, schedules, donations, requests, batches, storage, storageUnits,
    donorApplications, recipientApplications, accounts, users, reports, news, announcements, articles, events, myEvents,
    content, notifications, sync, account,
    profile, more, approvals, siteSettings,
    screening, mySchedule, donationHistory, childInfo, assessment, requestMilk, myRequestHistory,
    recipients, donors, requestHistory, laboratory, pasteurization, transfers, dispensing, deliveries, staff, outposts, auditLogs,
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

const generalStaffPermissions = ['donors.manage', 'recipients.manage', 'requests.manage'];

Portal portalOf(AppUser u) {
  if (u.isAdmin) return Portal.admin;
  if (u.isDonor) return Portal.donor;
  if (u.isRecipient) return Portal.recipient;
  final specialized = u.permissions.any((p) => !generalStaffPermissions.contains(p));
  return specialized ? Portal.specializedStaff : Portal.staff;
}
