import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/local_query.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';
import 'user_pages.dart';

// ============================================================ staff management

/// Staff and administrator accounts: status, permissions and scopes.
/// Activation and deactivation may be applied to several accounts at once.
class StaffManagementPage extends StatefulWidget {
  const StaffManagementPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<StaffManagementPage> createState() => _StaffManagementPageState();
}

class _StaffManagementPageState extends State<StaffManagementPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/users', sortKey: 'fullName', ascending: true, fixed: const {'staffOnly': 'true'})
    ..load();

  ApiClient get _api => widget.auth.api;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  bool _isSelf(RecordRow r) => '${r['_id']}' == widget.auth.user!.id;
  bool _may(String action) => widget.auth.user!.canDo('users', action);

  Future<void> _setStatus(List<RecordRow> rows, String status) async {
    final targets = rows.where((r) => !_isSelf(r) && r['accountStatus'] != status).toList();
    if (targets.isEmpty) {
      showSnack(context, 'Nothing to change. Your own account is never changed here.');
      return;
    }
    final ok = await showDecisionDialog(context,
        title: status == 'Active' ? 'Activate accounts' : 'Deactivate accounts',
        message: '${targets.length} account${targets.length == 1 ? '' : 's'}: ${targets.map((r) => r['fullName']).join(', ')}.'
            '${status == 'Deactivated' ? ' They are signed out and cannot sign in until reactivated.' : ''}',
        confirm: status == 'Active' ? 'Activate' : 'Deactivate',
        destructive: status == 'Deactivated');
    if (ok == null) return;
    var failed = 0;
    for (final r in targets) {
      try {
        await _api.patch('/users/${r['_id']}/status', body: {'status': status});
      } catch (_) {
        failed++;
      }
    }
    if (mounted) showSnack(context, failed == 0 ? 'Accounts updated.' : '$failed account(s) could not be updated.');
  }

  Future<void> _reset(RecordRow r) async {
    final ok = await showDecisionDialog(context,
        title: 'Reset password for ${r['fullName']}?',
        message: 'A temporary password is issued. They must change it at the next sign-in.',
        confirm: 'Reset password');
    if (ok == null) return;
    try {
      final res = await _api.post('/users/${r['_id']}/reset-password');
      if (!mounted) return;
      await showCredentialsDialog(context, fullName: '${r['fullName']}', credentials: mapOf(res.data));
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Staff Management',
      subtitle: 'Staff and administrator accounts, their permissions and facility or outpost scopes.',
      actions: [
        if (_may('create')) FilledButton.icon(
          onPressed: () async {
            if (await createStaffAccount(context, widget.auth)) await _q.load();
          },
          icon: const Icon(Icons.person_add_alt),
          label: const Text('New staff account'),
        ),
      ],
      children: [
        FilterToolbar(
          query: _q,
          searchHint: 'Name or username',
          filters: const [
            FilterOption('role', 'Role', ['Staff', 'Admin', 'SuperAdmin']),
            FilterOption('accountStatus', 'Account status', ['PendingActivation', 'Active', 'Deactivated']),
          ],
        ),
        PortalTable(
          query: _q,
          columns: [
            TableCol.field('Name', 'fullName', sortKey: 'fullName', flex: 2),
            TableCol.field('Username', 'username', sortKey: 'username'),
            TableCol.field('Role', 'role', sortKey: 'role'),
            TableCol('Permissions', (r) => permissionCell(context, r), flex: 3, text: permissionColumnText),
            TableCol('Scope', (r) {
              final s = [...((r['facilities'] as List?) ?? const []), ...((r['outposts'] as List?) ?? const [])];
              return Text(s.isEmpty ? 'All' : s.join(', '), maxLines: 2, overflow: TextOverflow.ellipsis);
            }, flex: 2, text: (r) => [...((r['facilities'] as List?) ?? const []), ...((r['outposts'] as List?) ?? const [])].join(', ')),
            TableCol('Last sign-in', (r) => Text(when(r['lastLoginAt'])), sortKey: 'lastLoginAt', text: (r) => when(r['lastLoginAt'])),
            TableCol.status('Status', 'accountStatus', sortKey: 'accountStatus'),
          ],
          rowActions: [
            RowAction('Edit', Icons.edit_outlined, (r) async {
              if (await editStaffAccount(context, widget.auth, r)) await _q.load();
            }, visible: (r) => _may('edit') && canManageAccount(widget.auth.user!, r)),
            RowAction('Edit permissions', Icons.admin_panel_settings_outlined, (r) async {
              if (await editAccountPermissions(context, widget.auth, r)) await _q.load();
            }, visible: (r) => canEditPermissions(widget.auth.user!, r)),
            RowAction('Reset password', Icons.lock_reset, _reset, visible: (r) => _may('manage') && !_isSelf(r)),
            RowAction('Activate', Icons.check_circle_outline, (r) => _setStatus([r], 'Active').then((_) => _q.load()),
                visible: (r) => _may('manage') && !_isSelf(r) && r['accountStatus'] == 'Deactivated'),
            RowAction('Deactivate', Icons.block, (r) => _setStatus([r], 'Deactivated').then((_) => _q.load()),
                visible: (r) => _may('manage') && !_isSelf(r) && r['accountStatus'] != 'Deactivated', destructive: true),
          ],
          bulkActions: [
            BulkAction('Activate', Icons.check_circle_outline, (rows) => _setStatus(rows, 'Active')),
            BulkAction('Deactivate', Icons.block, (rows) => _setStatus(rows, 'Deactivated')),
          ],
        ),
      ],
    );
  }
}

// ============================================================ outposts

String _hours(Map<String, dynamic> r) =>
    [((r['operatingDays'] as List?) ?? const []).join(', '), r['operatingHours'] ?? ''].where((x) => '$x'.isNotEmpty).join(' ');

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

class OutpostsPage extends StatefulWidget {
  const OutpostsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<OutpostsPage> createState() => _OutpostsPageState();
}

class _OutpostsPageState extends State<OutpostsPage> {
  // The whole list is fetched once (the backend caps it at 500), then searched,
  // filtered, sorted and paged in memory for the table.
  late final LocalQuery _q = LocalQuery(
    api: widget.auth.api,
    path: '/outposts',
    params: const {'active': 'all', 'withStats': 'true'},
    searchKeys: const ['name', 'barangay', 'address', 'contactPerson', 'contactNumber'],
    sortKey: 'name',
    ascending: true,
  )..load();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  ApiClient get _api => widget.auth.api;

  Future<void> _edit([RecordRow? r]) async {
    // The dialog sends the request itself, so a server error (for example a
    // duplicate name) is shown inside the form and the input is kept.
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _OutpostDialog(
        initial: r,
        api: _api,
        onSave: (body) => r == null ? _api.post('/outposts', body: body) : _api.patch('/outposts/${r['_id']}', body: body),
      ),
    );
    if (saved != true) return;
    if (mounted) showSnack(context, r == null ? 'Outpost added.' : 'Outpost updated.');
    await _q.refresh();
  }

  Future<void> _toggle(RecordRow r) async {
    final active = r['active'] == true;
    final open = mapOf(r['stats'])['openSchedules'] ?? 0;
    final ok = await showDecisionDialog(context,
        title: active ? 'Deactivate ${r['name']}?' : 'Reactivate ${r['name']}?',
        message: active
            ? 'Donors and staff will no longer be able to choose this outpost. Past schedules and donations keep it.'
                '${open > 0 ? ' It still has $open open schedule(s); they stay as they are, so review them.' : ''}'
            : 'Donors and staff can choose this outpost again.',
        confirm: active ? 'Deactivate' : 'Reactivate',
        destructive: active);
    if (ok == null) return;
    try {
      await _api.patch('/outposts/${r['_id']}', body: {'active': !active});
      if (mounted) showSnack(context, active ? 'Outpost deactivated.' : 'Outpost reactivated.');
      await _q.refresh();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _delete(RecordRow r) async {
    final ok = await showDecisionDialog(context,
        title: 'Delete ${r['name']}?',
        message: 'This permanently removes the outpost. It is only allowed when no schedule, donation or staff scope uses it. '
            'Otherwise deactivate it to keep the history.',
        confirm: 'Delete',
        destructive: true);
    if (ok == null) return;
    try {
      await _api.delete('/outposts/${r['_id']}');
      if (mounted) showSnack(context, 'Outpost deleted.');
      await _q.refresh();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return PortalPage(
      title: 'Outposts',
      subtitle: 'Milk collection outposts. Totals come from recorded donations and open schedules.',
      actions: [
        FilledButton.icon(onPressed: () => _edit(), icon: const Icon(Icons.add_location_alt_outlined), label: const Text('Add outpost')),
      ],
      children: [
        const InfoBanner('Outposts that have schedules, donations or staff scopes are deactivated, never deleted, and keep their name. '
            'Active outposts appear as collection posts in the donor drop-off form and in collection scheduling; '
            '"Sample" posts are labelled as unverified there.'),
        FilterToolbar(
          query: _q,
          searchHint: 'Name, barangay, address or contact',
          filters: const [
            FilterOption('active', 'Status', ['true', 'false'], labels: {'true': 'Active', 'false': 'Inactive'}),
            FilterOption('isSample', 'Type', ['false', 'true'], labels: {'false': 'Verified', 'true': 'Sample'}),
          ],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No outposts found. Add the official outposts of the Human Milk Bank.',
          onRowTap: _edit,
          columns: [
            TableCol.field('Name', 'name', sortKey: 'name', flex: 2),
            TableCol.field('Barangay', 'barangay', sortKey: 'barangay'),
            TableCol('Address', (r) => Text('${r['address'] ?? ''}', overflow: TextOverflow.ellipsis, maxLines: 2), flex: 3,
                text: (r) => '${r['address'] ?? ''}'),
            TableCol('Hours', (r) => Text(_hours(r), overflow: TextOverflow.ellipsis, maxLines: 2), flex: 2, text: _hours),
            TableCol('Contact', (r) => Text(_contact(r), overflow: TextOverflow.ellipsis, maxLines: 2), flex: 2, text: _contact),
            TableCol('Donations', (r) => Text('${mapOf(r['stats'])['donations'] ?? 0}'), sortKey: 'stats.donations', numeric: true,
                text: (r) => '${mapOf(r['stats'])['donations'] ?? 0}'),
            TableCol('Volume', (r) => Text(ml(mapOf(r['stats'])['volumeMl'] ?? 0)), sortKey: 'stats.volumeMl', numeric: true,
                text: (r) => ml(mapOf(r['stats'])['volumeMl'] ?? 0)),
            TableCol('Open schedules', (r) => Text('${mapOf(r['stats'])['openSchedules'] ?? 0}'), sortKey: 'stats.openSchedules', numeric: true,
                text: (r) => '${mapOf(r['stats'])['openSchedules'] ?? 0}'),
            TableCol(
              'Status',
              (r) => Wrap(spacing: 4, runSpacing: 4, children: [
                StatusBadge(r['active'] == true ? 'Active' : 'Inactive'),
                if (r['isSample'] == true) const StatusBadge('Sample'),
              ]),
              sortKey: 'active',
              text: (r) => [r['active'] == true ? 'Active' : 'Inactive', if (r['isSample'] == true) 'Sample'].join(', '),
            ),
          ],
          rowActions: [
            RowAction('Edit', Icons.edit_outlined, _edit),
            RowAction('Deactivate', Icons.block, _toggle, visible: (r) => r['active'] == true, destructive: true),
            RowAction('Reactivate', Icons.check_circle_outline, _toggle, visible: (r) => r['active'] != true),
            // Offered only when the totals show no history; the server checks schedules, donations and staff scopes again.
            RowAction('Delete', Icons.delete_outline, _delete, visible: _unused, destructive: true),
          ],
        ),
      ],
    );
  }
}

String _contact(Map<String, dynamic> r) =>
    [r['contactPerson'], r['contactNumber']].where((x) => x != null && '$x'.trim().isNotEmpty).join(' · ');

bool _unused(Map<String, dynamic> r) {
  final s = mapOf(r['stats']);
  return (s['donations'] ?? 0) == 0 && (s['openSchedules'] ?? 0) == 0;
}

/// Add/Edit outpost form. Pops true once [onSave] succeeds.
///
/// Built on [Dialog], not [AlertDialog]: AlertDialog sizes its content with
/// IntrinsicWidth, and [FormGrid] is a LayoutBuilder, which cannot report
/// intrinsic sizes. That combination left render boxes without a size and caused
/// "Cannot hit test a render box with no size". Here the form gets real width
/// constraints (up to 680 px, narrower on small screens) and scrolls when tall.
class _OutpostDialog extends StatefulWidget {
  const _OutpostDialog({this.initial, required this.api, required this.onSave});
  final Map<String, dynamic>? initial;
  final ApiClient api;
  final Future<void> Function(Map<String, dynamic> body) onSave;

  @override
  State<_OutpostDialog> createState() => _OutpostDialogState();
}

class _OutpostDialogState extends State<_OutpostDialog> {
  final _form = GlobalKey<FormState>();
  late final Map<String, TextEditingController> _c = {
    for (final k in const ['name', 'barangay', 'address', 'contactPerson', 'contactNumber', 'operatingHours', 'notes'])
      k: TextEditingController(text: '${widget.initial?[k] ?? ''}'),
  };
  late final Set<String> _days = {for (final d in (widget.initial?['operatingDays'] as List?) ?? const []) '$d'};
  late final Set<String> _personnel = {
    for (final p in (widget.initial?['assignedPersonnel'] as List?) ?? const []) p is Map ? '${p['_id']}' : '$p',
  };
  late bool _sample = widget.initial?['isSample'] == true;
  late bool _active = widget.initial == null || widget.initial!['active'] == true;
  List<Map<String, dynamic>> _staff = const [];
  bool _saving = false;
  String? _error;

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave({
        for (final e in _c.entries) e.key: e.value.text.trim(),
        'operatingDays': [for (final d in _weekdays) if (_days.contains(d)) d],
        'assignedPersonnel': _personnel.toList(),
        'isSample': _sample,
        'active': _active,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  static String? _contactError(String? v) {
    final s = (v ?? '').trim();
    if (s.isEmpty) return null;
    if (!RegExp(r'^[0-9+()\-\s]+$').hasMatch(s)) return 'Use digits, spaces, +, ( ) or - only';
    return null;
  }

  @override
  void initState() {
    super.initState();
    widget.api.get('/schedules/personnel').then((r) {
      if (mounted) setState(() => _staff = asMaps(r.data));
    }).catchError((Object _) {});
  }

  @override
  void dispose() {
    for (final c in _c.values) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Dialog(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        // Fills the allowed width so FormGrid's LayoutBuilder gets a bounded, non-zero width.
        child: SizedBox(
          width: double.infinity,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 8),
              child: Text(widget.initial == null ? 'Add outpost' : 'Edit ${widget.initial!['name']}', style: theme.textTheme.headlineSmall),
            ),
            if (_saving) const LinearProgressIndicator(),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 8),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  if (_error != null) ErrorBanner(_error!),
                  _fields(),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 20),
              child: Wrap(alignment: WrapAlignment.end, spacing: 8, runSpacing: 8, children: [
                TextButton(onPressed: _saving ? null : () => Navigator.pop(context), child: const Text('Cancel')),
                FilledButton(onPressed: _saving ? null : _submit, child: Text(widget.initial == null ? 'Add outpost' : 'Save changes')),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _fields() {
    return Form(
          key: _form,
          child: FormGrid(maxColumns: 2, minFieldWidth: 260, children: [
            FormSpan(
              TextFormField(
                controller: _c['name'],
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Outpost name *'),
                validator: (v) => (v ?? '').trim().length < 2 ? 'Enter the outpost name' : null,
              ),
              span: 2,
            ),
            FormSpan(TextFormField(
              controller: _c['barangay'],
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Barangay *'),
              validator: (v) => Validators.required(v, 'Barangay'),
            )),
            FormSpan(TextFormField(controller: _c['operatingHours'], maxLength: 60, decoration: const InputDecoration(labelText: 'Operating hours (e.g. 8:00 AM - 12:00 PM)'))),
            FormSpan(
                TextFormField(
                  controller: _c['address'],
                  maxLength: 300,
                  decoration: const InputDecoration(labelText: 'Complete address *'),
                  validator: (v) => (v ?? '').trim().length < 5 ? 'Enter the complete address' : null,
                ),
                span: 2),
            FormSpan(
              Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Operating days'),
                const SizedBox(height: 6),
                Wrap(spacing: 6, runSpacing: 6, children: [
                  for (final d in _weekdays)
                    FilterChip(
                      label: Text(d),
                      selected: _days.contains(d),
                      onSelected: (v) => setState(() => v ? _days.add(d) : _days.remove(d)),
                    ),
                ]),
              ]),
              span: 2,
            ),
            FormSpan(TextFormField(controller: _c['contactPerson'], maxLength: 150, decoration: const InputDecoration(labelText: 'Contact person'))),
            FormSpan(TextFormField(
              controller: _c['contactNumber'],
              maxLength: 20,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Contact number'),
              validator: _contactError,
            )),
            if (_staff.isNotEmpty)
              FormSpan(
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Assigned collection personnel'),
                  const SizedBox(height: 6),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    for (final p in _staff)
                      FilterChip(
                        label: Text('${p['fullName']}'),
                        selected: _personnel.contains('${p['_id']}'),
                        onSelected: (v) => setState(() => v ? _personnel.add('${p['_id']}') : _personnel.remove('${p['_id']}')),
                      ),
                  ]),
                ]),
                span: 2,
              ),
            FormSpan(TextFormField(controller: _c['notes'], maxLength: 500, decoration: const InputDecoration(labelText: 'Notes')), span: 2),
            FormSpan(
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _active,
                onChanged: (v) => setState(() => _active = v),
                title: const Text('Available for collection'),
                subtitle: const Text('Off hides this outpost from donor drop-off forms and collection scheduling. History is kept.'),
              ),
              span: 2,
            ),
            FormSpan(
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _sample,
                onChanged: (v) => setState(() => _sample = v ?? false),
                title: const Text('Sample record (not verified)'),
                subtitle: const Text('Donors see this post labelled as a sample. Clear it once the address and contact are verified.'),
              ),
              span: 2,
            ),
          ]),
    );
  }
}

// ============================================================ audit logs

class AuditLogsPage extends StatefulWidget {
  const AuditLogsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AuditLogsPage> createState() => _AuditLogsPageState();
}

const _entityTypes = [
  'User', 'Donor', 'DonorApplication', 'Recipient', 'RecipientApplication', 'Schedule', 'Donation', 'Inventory', 'MilkBatch', 'Request',
  'StorageUnit', 'Outpost', 'Announcement', 'Article', 'Event', 'SiteSettings', 'File',
];

class _AuditLogsPageState extends State<AuditLogsPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/audit-logs', sortKey: 'createdAt', pageSize: 50)..load();
  DateTimeRange? _range;
  Map<String, dynamic>? _selected;

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _pickRange() async {
    final r = await showDateRangePicker(context: context, firstDate: DateTime(2024), lastDate: DateTime.now(), initialDateRange: _range);
    if (r == null) return;
    setState(() => _range = r);
    _q.setFilter('from', DateTime(r.start.year, r.start.month, r.start.day).toUtc().toIso8601String());
    _q.setFilter('to', DateTime(r.end.year, r.end.month, r.end.day, 23, 59, 59).toUtc().toIso8601String());
  }

  @override
  Widget build(BuildContext context) {
    final table = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FilterToolbar(
        query: _q,
        searchHint: 'Action, e.g. request. or outpost.created',
        filters: const [FilterOption('entityType', 'Record type', _entityTypes, labels: {})],
        actions: [
          OutlinedButton.icon(
            onPressed: _pickRange,
            icon: const Icon(Icons.date_range),
            label: Text(_range == null ? 'Date range' : '${formatDate(_range!.start)} to ${formatDate(_range!.end)}'),
          ),
          if (_range != null)
            IconButton(
              tooltip: 'Clear dates',
              icon: const Icon(Icons.close),
              onPressed: () {
                setState(() => _range = null);
                _q.setFilter('from', null);
                _q.setFilter('to', null);
              },
            ),
        ],
      ),
      PortalTable(
        query: _q,
        onRowTap: (r) => setState(() => _selected = r),
        columns: [
          TableCol('Time', (r) => Text(when(r['createdAt'])), sortKey: 'createdAt', text: (r) => when(r['createdAt'])),
          TableCol('User', (r) => Text('${mapOf(r['actor'])['fullName'] ?? 'System'}', overflow: TextOverflow.ellipsis), flex: 2,
              text: (r) => '${mapOf(r['actor'])['fullName'] ?? 'System'}'),
          TableCol.field('Role', 'actorRole'),
          TableCol.field('Action', 'action', sortKey: 'action', flex: 2),
          TableCol.field('Record type', 'entityType', sortKey: 'entityType'),
        ],
      ),
    ]);
    final sel = _selected;
    return PortalPage(
      title: 'Audit Logs',
      subtitle: 'Every recorded action, newest first. Entries cannot be edited or deleted.',
      children: [
        if (sel == null)
          table
        else
          LayoutBuilder(builder: (context, c) {
          final detail = Panel(
                title: '${sel['action']}',
                trailing: IconButton(tooltip: 'Close', icon: const Icon(Icons.close), onPressed: () => setState(() => _selected = null)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  FieldList([
                    ('Time', when(sel['createdAt'])),
                    ('User', '${mapOf(sel['actor'])['fullName'] ?? 'System'} (${sel['actorRole'] ?? '—'})'),
                    ('Record type', sel['entityType']?.toString()),
                    ('Record id', sel['entityId']?.toString()),
                    ('IP address', sel['ip']?.toString()),
                  ], minColumnWidth: 180),
                  gap,
                  Text('Details', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Container(
                    padding: const EdgeInsets.all(12),
                    color: MilkLinkColors.paleBlue.withValues(alpha: 0.4),
                    child: SelectableText(const JsonEncoder.withIndent('  ').convert(sel['details'] ?? {}),
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 12)),
                  ),
                ]),
              );
          // Side by side only when both fit; tablets and phones show the
          // selected entry above the table.
          if (c.maxWidth < 900) {
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [detail, gap, table]);
          }
          return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(flex: 3, child: table),
            const SizedBox(width: MilkLinkSpacing.md),
            Expanded(flex: 2, child: detail),
          ]);
          }),
      ],
    );
  }
}
