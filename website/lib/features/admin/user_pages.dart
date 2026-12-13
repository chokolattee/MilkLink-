import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

/// Whether the signed-in admin may change this account. Your own account and
/// SuperAdmins are never changed here; only a SuperAdmin may change an Admin.
/// The backend applies the same rule.
bool canManageAccount(AppUser me, Map<String, dynamic> u) {
  if ('${u['_id']}' == me.id || u['role'] == 'SuperAdmin') return false;
  if (u['role'] == 'Admin') return me.isSuperAdmin;
  return true;
}

/// Whether the signed-in administrator may edit this account's permissions:
/// a Staff or Admin account they may manage, and the users:assign action.
bool canEditPermissions(AppUser me, Map<String, dynamic> u) =>
    canManageAccount(me, u) && (u['role'] == 'Staff' || u['role'] == 'Admin') && me.canDo('users', 'assign');

/// Permissions column: Staff and Admin show a summary, SuperAdmin full access,
/// donor and recipient accounts "Not applicable".
String permissionColumnText(Map<String, dynamic> u) => switch ('${u['role']}') {
      'SuperAdmin' => 'Full System Access',
      'Staff' || 'Admin' => grantSummary(((u['permissions'] as List?) ?? const []).map((e) => '$e').toList()),
      _ => 'Not applicable',
    };

/// Table cell for the Permissions column: the summary, plus a link to the full list.
Widget permissionCell(BuildContext context, Map<String, dynamic> u) {
  final text = permissionColumnText(u);
  final scoped = u['role'] == 'Staff' || u['role'] == 'Admin';
  return Row(children: [
    Flexible(
      child: Text(text,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: u['role'] == 'SuperAdmin' ? const TextStyle(fontWeight: FontWeight.w600, color: MilkLinkColors.primary) : null),
    ),
    if (scoped && ((u['permissions'] as List?) ?? const []).isNotEmpty)
      IconButton(
        tooltip: 'View all permissions',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.visibility_outlined, size: 18),
        onPressed: () => showPermissionList(context, u),
      ),
  ]);
}

/// Edit Permissions: opens the editor and saves the new set. Returns true when saved.
Future<bool> editAccountPermissions(BuildContext context, AuthController auth, Map<String, dynamic> u) async {
  final result = await showPermissionEditor(context, me: auth.user!, api: auth.api, account: u);
  if (result == null || !context.mounted) return false;
  try {
    await auth.api.put('/users/${u['_id']}/permissions', body: {'permissions': result.permissions});
    if (result.reportAssignments != null) {
      await auth.api.put('/users/${u['_id']}/report-access', body: {'assignments': result.reportAssignments});
    }
    if (context.mounted) showSnack(context, 'Permissions saved for ${u['fullName']}.');
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, errorText(e));
    return false;
  }
}

/// Opens the staff account form, creates the account and shows its one-time
/// credentials, then offers to assign permissions (new accounts start with none).
/// Returns true when an account was created.
Future<bool> createStaffAccount(BuildContext context, AuthController auth) async {
  final body = await showDialog<Map<String, dynamic>>(context: context, builder: (_) => UserFormDialog(canCreateAdmin: auth.user!.isSuperAdmin));
  if (body == null || !context.mounted) return false;
  try {
    final data = mapOf((await auth.api.post('/users', body: body)).data);
    if (!context.mounted) return true;
    final user = mapOf(data['user']);
    await showCredentialsDialog(context, fullName: '${user['fullName']}', credentials: mapOf(data['credentials']));
    if (!context.mounted || !canEditPermissions(auth.user!, user)) return true;
    final assign = await confirmDialog(context,
        title: 'Assign permissions now?',
        message: '${user['fullName']} has no module access yet and sees only Account Settings until permissions are assigned.',
        confirm: 'Assign permissions');
    if (assign && context.mounted) await editAccountPermissions(context, auth, user);
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, errorText(e));
    return false;
  }
}

/// Edits a Staff or Admin account. Returns true when saved.
Future<bool> editStaffAccount(BuildContext context, AuthController auth, Map<String, dynamic> u) async {
  final body = await showDialog<Map<String, dynamic>>(
    context: context,
    builder: (_) => UserFormDialog(existing: u, canCreateAdmin: auth.user!.isSuperAdmin),
  );
  if (body == null || !context.mounted) return false;
  try {
    await auth.api.patch('/users/${u['_id']}', body: body);
    if (context.mounted) showSnack(context, 'Account saved.');
    return true;
  } catch (e) {
    if (context.mounted) showSnack(context, errorText(e));
    return false;
  }
}

/// Admin: every account (staff, administrators, donors and recipients).
class UserManagementPage extends StatefulWidget {
  const UserManagementPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<UserManagementPage> createState() => _UserManagementPageState();
}

class _UserManagementPageState extends State<UserManagementPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/users', sortKey: 'createdAt')..load();
  AuthController get _auth => widget.auth;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  bool _can(RecordRow r) => canManageAccount(_auth.user!, r);
  bool _may(String action) => _auth.user!.canDo('users', action);

  Future<void> _setStatus(RecordRow u) async {
    final deactivate = u['accountStatus'] != 'Deactivated';
    final ok = await showDecisionDialog(context,
        title: deactivate ? 'Deactivate account?' : 'Reactivate account?',
        message: deactivate ? '${u['fullName']} will be signed out and cannot log in.' : '${u['fullName']} will be able to log in again.',
        confirm: deactivate ? 'Deactivate' : 'Reactivate',
        destructive: deactivate);
    if (ok == null) return;
    try {
      await _auth.api.patch('/users/${u['_id']}/status', body: {'status': deactivate ? 'Deactivated' : 'Active'});
      if (mounted) showSnack(context, 'Account updated.');
      await _q.load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _reset(RecordRow u) async {
    final ok = await showDecisionDialog(context,
        title: 'Reset password?', message: 'A new temporary password is issued and ${u['fullName']} is signed out everywhere.', confirm: 'Reset');
    if (ok == null) return;
    try {
      final r = await _auth.api.post('/users/${u['_id']}/reset-password');
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: '${u['fullName']}', credentials: mapOf(r.data));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'User Management',
      subtitle: 'All MilkLink accounts. Donor and recipient logins are issued from Account Distribution.',
      actions: [
        if (_may('create'))
          FilledButton.icon(
            onPressed: () async {
              if (await createStaffAccount(context, _auth)) await _q.load();
            },
            icon: const Icon(Icons.person_add),
            label: const Text('New staff account'),
          ),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: 'Name or username', filters: const [
          FilterOption('role', 'Role', ['Staff', 'Admin', 'SuperAdmin', 'Donor', 'Recipient']),
          FilterOption('accountStatus', 'Account status', ['PendingActivation', 'Active', 'Deactivated']),
        ]),
        PortalTable(
          query: _q,
          emptyMessage: 'No users found.',
          columns: [
            TableCol.field('Name', 'fullName', sortKey: 'fullName', flex: 2),
            TableCol.field('Username', 'username', sortKey: 'username'),
            TableCol('Role', (r) => Text(statusLabel('${r['role']}')), sortKey: 'role', text: (r) => statusLabel('${r['role']}')),
            TableCol('Permissions', (r) => permissionCell(context, r), flex: 2, text: permissionColumnText),
            TableCol('Created', (r) => Text(day(r['createdAt'])), sortKey: 'createdAt', text: (r) => day(r['createdAt'])),
            TableCol('Last sign-in', (r) => Text(when(r['lastLoginAt'])), sortKey: 'lastLoginAt', text: (r) => when(r['lastLoginAt'])),
            TableCol.status('Status', 'accountStatus', sortKey: 'accountStatus'),
          ],
          rowActions: [
            RowAction('Edit', Icons.edit_outlined, (r) async {
              if (await editStaffAccount(context, _auth, r)) await _q.load();
            }, visible: (r) => _may('edit') && _can(r) && (r['role'] == 'Staff' || r['role'] == 'Admin')),
            RowAction('Edit permissions', Icons.admin_panel_settings_outlined, (r) async {
              if (await editAccountPermissions(context, _auth, r)) await _q.load();
            }, visible: (r) => canEditPermissions(_auth.user!, r)),
            RowAction('View permissions', Icons.visibility_outlined, (r) => showPermissionList(context, r),
                visible: (r) => (r['role'] == 'Staff' || r['role'] == 'Admin') && !canEditPermissions(_auth.user!, r)),
            RowAction('Reset password', Icons.lock_reset, _reset, visible: (r) => _may('manage') && _can(r)),
            RowAction('Reactivate', Icons.check_circle_outline, _setStatus,
                visible: (r) => _may('manage') && _can(r) && r['accountStatus'] == 'Deactivated'),
            RowAction('Deactivate', Icons.block, _setStatus,
                visible: (r) => _may('manage') && _can(r) && r['accountStatus'] != 'Deactivated', destructive: true),
          ],
        ),
      ],
    );
  }
}

// ============================================================ account distribution

/// Issues usernames and temporary passwords to verified donors and approved
/// recipients who do not have an account yet. The password is shown once.
class AccountDistributionPage extends StatefulWidget {
  const AccountDistributionPage({super.key, required this.auth, String? kind}) : _kind = kind;
  final AuthController auth;
  final String? _kind;

  @override
  State<AccountDistributionPage> createState() => _AccountDistributionPageState();
}

class _AccountDistributionPageState extends State<AccountDistributionPage> {
  // Account Distribution lists both kinds; issuing needs accounts:create.
  bool get _canDonors => widget.auth.user!.hasModule('accounts');
  bool get _canRecipients => widget.auth.user!.hasModule('accounts');
  bool get _canIssue => widget.auth.user!.canDo('accounts', 'create');

  late final String _kind = switch (widget._kind) {
    'recipient' when _canRecipients => 'recipient',
    'donor' when _canDonors => 'donor',
    _ => _canDonors ? 'donor' : 'recipient',
  };
  bool get _donors => _kind == 'donor';

  late final PagedQuery _q = PagedQuery(
    api: widget.auth.api,
    path: _donors ? '/donors' : '/recipients',
    sortKey: _donors ? 'applicationDate' : 'registrationDate',
    fixed: _donors ? const {'verificationStatus': 'Verified', 'hasAccount': 'false'} : const {'status': 'Active', 'hasAccount': 'false'},
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  String _name(RecordRow p) {
    if (_donors) return p['fullName']?.toString() ?? '${p['firstName'] ?? ''} ${p['lastName'] ?? ''}'.trim();
    final g = mapOf(p['guardian']);
    return p['guardianFullName']?.toString() ?? '${g['firstName'] ?? ''} ${g['lastName'] ?? ''}'.trim();
  }

  Future<void> _issue(RecordRow p) async {
    final ok = await confirmDialog(context,
        title: 'Issue account?', message: 'Create a MilkLink login for ${_name(p)}? The temporary password is shown only once.', confirm: 'Issue');
    if (!ok) return;
    try {
      final r = await widget.auth.api.post(_donors ? '/donors/${p['_id']}/account' : '/recipients/${p['_id']}/account');
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: _name(p), credentials: mapOf(r.data));
      await _q.load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Account Distribution',
      subtitle: 'Approved applicants waiting for their MilkLink login.',
      actions: [
        if (_canDonors && _canRecipients)
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'donor', label: Text('Donors'), icon: Icon(Icons.volunteer_activism)),
              ButtonSegment(value: 'recipient', label: Text('Recipients'), icon: Icon(Icons.child_care)),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => milkLinkGo(context, Uri(path: Modules.accounts.path, queryParameters: {'kind': s.first}).toString()),
          ),
      ],
      children: [
        FilterToolbar(query: _q, searchHint: _donors ? 'Donor name or code' : 'Recipient, guardian or child'),
        PortalTable(
          query: _q,
          emptyMessage: 'No approved applicants are waiting for an account.',
          columns: _donors
              ? [
                  TableCol.field('Donor code', 'donorCode', sortKey: 'donorCode'),
                  TableCol('Name', (r) => Text(_name(r)), sortKey: 'lastName', flex: 2, text: _name),
                  TableCol.field('Contact', 'contactNumber'),
                  TableCol('Type', (r) => Text(statusLabel('${r['donorType'] ?? ''}')), sortKey: 'donorType', text: (r) => '${r['donorType'] ?? ''}'),
                  TableCol('Applied', (r) => Text(day(r['applicationDate'])), sortKey: 'applicationDate', text: (r) => day(r['applicationDate'])),
                ]
              : [
                  TableCol.field('Recipient code', 'recipientCode', sortKey: 'recipientCode'),
                  TableCol('Guardian', (r) => Text(_name(r)), sortKey: 'guardian', flex: 2, text: _name),
                  TableCol('Contact', (r) => Text('${mapOf(r['guardian'])['contactNumber'] ?? ''}'), text: (r) => '${mapOf(r['guardian'])['contactNumber'] ?? ''}'),
                  TableCol('Child', (r) => Text('${mapOf(r['child'])['name'] ?? ''}'), sortKey: 'childName', text: (r) => '${mapOf(r['child'])['name'] ?? ''}'),
                  TableCol('Registered', (r) => Text(day(r['registrationDate'])), sortKey: 'registrationDate', text: (r) => day(r['registrationDate'])),
                ],
          rowActions: [RowAction('Issue account', Icons.key, _issue, visible: (_) => _canIssue)],
        ),
      ],
    );
  }
}
