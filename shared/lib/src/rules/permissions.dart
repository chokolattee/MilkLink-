/// Two-level staff and admin permissions. Mirrors
/// shared/contracts/permissions.json, which the backend enforces: keep both in step.
///
/// A module key ("donors") grants module access: the sidebar tab and its pages.
/// "<module>:<action>" ("donors:edit") grants one action inside it. An action
/// never counts without its module. SuperAdmin bypasses every check; Admin and
/// Staff hold only what is assigned. Donor and recipient accounts hold none.
library;

class PermissionAction {
  const PermissionAction(this.key, this.label);
  final String key;
  final String label;
}

class PermissionModule {
  const PermissionModule(this.key, this.label, this.actions, {this.adminOnly = false, this.locked = false});
  final String key;
  final String label;
  final List<PermissionAction> actions;

  /// Only Admin accounts may hold it (Staff never).
  final bool adminOnly;

  /// Always on for every staff and admin account (own account settings).
  final bool locked;

  String grant(String action) => '$key:$action';
}

class PermissionSection {
  const PermissionSection(this.title, this.modules);
  final String title;
  final List<PermissionModule> modules;
}

/// Short names for the action kinds, shown as chips in the editor and table.
const actionKindLabels = <String, String>{
  'view': 'View',
  'create': 'Create',
  'edit': 'Edit',
  'delete': 'Delete',
  'archive': 'Archive',
  'restore': 'Restore',
  'publish': 'Publish',
  'unpublish': 'Unpublish',
  'review': 'Review',
  'approve': 'Approve',
  'reject': 'Reject',
  'assign': 'Assign',
  'export': 'Export',
  'manage': 'Manage',
};

const _v = PermissionAction('view', 'View');

const permissionSections = <PermissionSection>[
  PermissionSection('Overview', [
    PermissionModule('home', 'Dashboard', [PermissionAction('view', 'View dashboard figures and work queues')]),
    PermissionModule('reports', 'Reports', [
      PermissionAction('view', 'Open the Reports module (required for assigned reports)'),
      PermissionAction('export', 'Legacy exports for accounts without report assignments'),
    ]),
    PermissionModule('audit-logs', 'Audit Logs', [PermissionAction('view', 'View audit logs')]),
  ]),
  PermissionSection('People', [
    PermissionModule('users', 'User Management', adminOnly: true, [
      PermissionAction('view', 'View staff and admin accounts'),
      PermissionAction('create', 'Create staff accounts'),
      PermissionAction('edit', 'Edit account details'),
      PermissionAction('manage', 'Deactivate, reactivate and reset passwords'),
      PermissionAction('assign', 'Edit staff permissions'),
    ]),
    PermissionModule('accounts', 'Account Distribution', [
      PermissionAction('view', 'View donors and recipients without accounts'),
      PermissionAction('create', 'Issue donor and recipient accounts'),
    ]),
    PermissionModule('donors', 'Donor Management', [
      PermissionAction('view', 'View donor records'),
      PermissionAction('edit', 'Edit donor records and children'),
      PermissionAction('review', 'Set donor eligibility'),
      PermissionAction('archive', 'Archive donor records'),
    ]),
    PermissionModule('donor-applications', 'Donor Applications', [
      PermissionAction('view', 'View donor applications'),
      PermissionAction('review', 'Mark under review or for correction, record screening results'),
      PermissionAction('approve', 'Approve applications'),
      PermissionAction('reject', 'Reject applications'),
    ]),
    PermissionModule('recipients', 'Recipient Management', [
      PermissionAction('view', 'View recipient records'),
      PermissionAction('edit', 'Edit recipient records'),
      PermissionAction('review', 'Record milk assessments'),
      PermissionAction('archive', 'Archive recipient records'),
    ]),
    PermissionModule('recipient-applications', 'Recipient Applications', [
      PermissionAction('view', 'View recipient applications'),
      PermissionAction('review', 'Mark under review or for correction'),
      PermissionAction('approve', 'Approve applications'),
      PermissionAction('reject', 'Reject applications'),
    ]),
  ]),
  PermissionSection('Operations', [
    PermissionModule('schedules', 'Collection Schedules', [
      PermissionAction('view', 'View collection schedules'),
      PermissionAction('create', 'Create schedules for donors'),
      PermissionAction('approve', 'Confirm requested pickups'),
      PermissionAction('reject', 'Reject requested pickups'),
      PermissionAction('assign', 'Assign collection personnel'),
      PermissionAction('edit', 'Reschedule, cancel, complete or mark missed'),
    ]),
    PermissionModule('donations', 'Donations', [
      PermissionAction('view', 'View donations'),
      PermissionAction('create', 'Record collected donations'),
      PermissionAction('edit', 'Receive into storage and attach waivers'),
      PermissionAction('review', 'Record donation screening'),
    ]),
    PermissionModule('storage', 'Inventory and Storage', [
      PermissionAction('view', 'View inventory and storage'),
      PermissionAction('create', 'Add storage facilities'),
      PermissionAction('edit', 'Update storage facilities'),
    ]),
    PermissionModule('batches', 'Milk Batches', [
      PermissionAction('view', 'View milk batches'),
      PermissionAction('create', 'Create batches'),
      PermissionAction('edit', 'Start, pasteurize and cool batches'),
      PermissionAction('review', 'Record laboratory tests'),
      PermissionAction('approve', 'Give final batch approval'),
      PermissionAction('delete', 'Delete batches that have not started'),
    ]),
  ]),
  PermissionSection('Distribution', [
    PermissionModule('requests', 'Milk Requests', [
      PermissionAction('view', 'View milk requests'),
      PermissionAction('create', 'File requests for registered recipients'),
      PermissionAction('review', 'Open request reviews'),
      PermissionAction('reject', 'Cancel requests'),
    ]),
    PermissionModule('dispensing', 'Dispensing and Distribution', [
      PermissionAction('view', 'View dispensing and stock'),
      PermissionAction('assign', 'Check availability and reserve milk'),
      PermissionAction('edit', 'Dispense and record hand-over'),
    ]),
    PermissionModule('request-history', 'Request History', [PermissionAction('view', 'View request history')]),
  ]),
  PermissionSection('Facilities', [
    PermissionModule('outposts', 'Outposts', [
      PermissionAction('view', 'View all outposts and totals'),
      PermissionAction('create', 'Add outposts and load samples'),
      PermissionAction('edit', 'Edit and deactivate outposts'),
      PermissionAction('delete', 'Delete unused outposts'),
    ]),
  ]),
  PermissionSection('Content', [
    PermissionModule('content', 'Content Management', [
      PermissionAction('view', 'View managed content'),
      PermissionAction('create', 'Create content, categories and tags'),
      PermissionAction('edit', 'Edit content, images and attendance'),
      PermissionAction('publish', 'Publish content'),
      PermissionAction('unpublish', 'Return published content to draft'),
      PermissionAction('archive', 'Archive content'),
      PermissionAction('restore', 'Restore archived content'),
      PermissionAction('delete', 'Permanently delete content'),
    ]),
  ]),
  PermissionSection('System', [
    PermissionModule('site-settings', 'System Settings', adminOnly: true, [
      PermissionAction('view', 'View system settings'),
      PermissionAction('edit', 'Edit Terms, Privacy Notice and site content'),
    ]),
    PermissionModule('notifications', 'Notifications', [PermissionAction('view', 'View notifications')]),
    PermissionModule('account', 'Account Settings', locked: true, [_v]),
  ]),
];

final List<PermissionModule> permissionModules = [for (final s in permissionSections) ...s.modules];
final Map<String, PermissionModule> permissionModuleByKey = {for (final m in permissionModules) m.key: m};

/// Every grant in catalogue order: module keys and "<module>:<action>".
final List<String> allPermissionGrants = [
  for (final m in permissionModules) ...[m.key, for (final a in m.actions) m.grant(a.key)],
];

final Set<String> lockedPermissionModules = {for (final m in permissionModules) if (m.locked) m.key};

/// Old module-level names still used by some screens -> the grants they stand
/// for at runtime (same as `legacy.<name>.runtime` in permissions.json).
const legacyPermissionGrants = <String, List<String>>{
  'donors.manage': ['donors:view', 'donor-applications:view'],
  'recipients.manage': ['recipients:view', 'recipient-applications:view'],
  'requests.manage': ['requests:view'],
  'collection.manage': ['schedules:view'],
  'storage.manage': ['storage:view'],
  'laboratory.manage': ['batches:review', 'donations:review'],
  'pasteurization.manage': ['batches:edit'],
  'inventory.manage': ['storage:view', 'dispensing:view'],
  'delivery.manage': ['dispensing:view'],
  'content.manage': ['content:view'],
};

/// Readable label for a grant: "Donor Management" or "Donor Management: Edit".
String grantLabel(String grant) {
  final parts = grant.split(':');
  final m = permissionModuleByKey[parts.first];
  if (m == null) return grant;
  if (parts.length == 1) return m.label;
  return '${m.label}: ${actionKindLabels[parts[1]] ?? parts[1]}';
}

/// Short summary for tables: "4 modules · 11 actions".
String grantSummary(List<String> grants) {
  final modules = grants.where((g) => !g.contains(':') && !lockedPermissionModules.contains(g)).length;
  final actions = grants.where((g) => g.contains(':') && grants.contains(g.split(':').first)).length;
  if (modules == 0) return 'No modules';
  return '$modules module${modules == 1 ? '' : 's'} · $actions action${actions == 1 ? '' : 's'}';
}
