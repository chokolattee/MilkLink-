import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'report_access_matrix.dart';
import 'widgets.dart';

/// Edit Permissions for one Staff or Admin account.
///
/// Level 1 is module access (a checkbox per sidebar module, grouped by the
/// sidebar sections). Level 2 lists that module's actions, shown only while
/// the module is on. Turning a module off keeps its actions out of the saved
/// set, so an action never grants access by itself.
///
/// Grants the signed-in administrator does not hold are disabled (the backend
/// refuses them too). Staff accounts never get admin-only modules.
/// Returns module grants and optional report assignments, or null when cancelled.
class PermissionEditorResult {
  const PermissionEditorResult({required this.permissions, this.reportAssignments});

  final List<String> permissions;
  final List<Map<String, dynamic>>? reportAssignments;
}

Future<PermissionEditorResult?> showPermissionEditor(
  BuildContext context, {
  required AppUser me,
  required ApiClient api,
  required Map<String, dynamic> account,
}) =>
    showDialog<PermissionEditorResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _PermissionEditorDialog(me: me, api: api, account: account),
    );

/// Read-only list of an account's permissions, grouped like the editor.
Future<void> showPermissionList(BuildContext context, Map<String, dynamic> account) => showDialog<void>(
      context: context,
      builder: (context) {
        final grants = ((account['permissions'] as List?) ?? const []).map((e) => '$e').toSet();
        final theme = Theme.of(context);
        return AlertDialog(
          title: Text('Permissions: ${account['fullName'] ?? account['username']}'),
          content: SizedBox(
            width: 560,
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                for (final s in permissionSections)
                  if (s.modules.any((m) => grants.contains(m.key))) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 12, bottom: 4),
                      child: Text(s.title.toUpperCase(), style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w700)),
                    ),
                    for (final m in s.modules)
                      if (grants.contains(m.key))
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.check_circle, color: MilkLinkColors.primary),
                          title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Wrap(spacing: 6, runSpacing: 4, children: [
                            for (final a in m.actions)
                              if (grants.contains(m.grant(a.key))) _ActionChip(a.key),
                            if (!m.actions.any((a) => grants.contains(m.grant(a.key)))) const Text('Module access only, no actions'),
                          ]),
                        ),
                  ],
                if (!grants.any((g) => !g.contains(':'))) const Text('No modules assigned.'),
              ]),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
        );
      },
    );

/// Short coloured label for one action kind, so View, Create, Edit, Delete,
/// Approve, Manage and Export are easy to tell apart.
class _ActionChip extends StatelessWidget {
  const _ActionChip(this.action);
  final String action;

  static const _danger = {'delete', 'reject'};
  static const _decide = {'approve', 'publish', 'assign', 'manage'};

  @override
  Widget build(BuildContext context) {
    final color = _danger.contains(action)
        ? MilkLinkColors.error
        : _decide.contains(action)
            ? MilkLinkColors.secondary
            : action == 'view'
                ? MilkLinkColors.text
                : MilkLinkColors.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(color: color.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10)),
      child: Text(actionKindLabels[action] ?? action, style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }
}

class _PermissionEditorDialog extends StatefulWidget {
  const _PermissionEditorDialog({required this.me, required this.api, required this.account});
  final AppUser me;
  final ApiClient api;
  final Map<String, dynamic> account;

  @override
  State<_PermissionEditorDialog> createState() => _PermissionEditorDialogState();
}

class _PermissionEditorDialogState extends State<_PermissionEditorDialog> {
  late final Set<String> _initial = ((widget.account['permissions'] as List?) ?? const []).map((e) => '$e').toSet();
  late final Set<String> _grants = {..._initial};
  late final bool _targetIsStaff = widget.account['role'] == 'Staff';
  late final Map<String, Set<String>> _initialReportAssignments = reportAssignmentsFromJson(widget.account['reportAccess']);
  late Map<String, Set<String>> _reportAssignments = _copyAssignments(_initialReportAssignments);
  Map<String, dynamic>? _reportCatalog;
  String? _reportCatalogError;

  @override
  void initState() {
    super.initState();
    if (widget.me.isSuperAdmin) _loadReportCatalog();
  }

  Future<void> _loadReportCatalog() async {
    try {
      final result = await widget.api.get('/users/report-access/catalog');
      if (mounted) setState(() => _reportCatalog = Map<String, dynamic>.from(result.data as Map));
    } catch (e) {
      if (mounted) setState(() => _reportCatalogError = errorText(e));
    }
  }

  Map<String, Set<String>> _copyAssignments(Map<String, Set<String>> source) => {
        for (final entry in source.entries) entry.key: {...entry.value},
      };

  bool get _reportAccessDirty {
    if (_reportAssignments.length != _initialReportAssignments.length) return true;
    for (final entry in _reportAssignments.entries) {
      final before = _initialReportAssignments[entry.key] ?? const <String>{};
      if (entry.value.length != before.length || !entry.value.containsAll(before)) return true;
    }
    return false;
  }

  /// Modules this account may hold at all.
  bool _allowedModule(PermissionModule m) => !m.locked && !(m.adminOnly && _targetIsStaff);

  /// Whether the signed-in administrator may grant this (they hold it themselves).
  bool _mine(String grant) => widget.me.holds(grant);

  bool _editableModule(PermissionModule m) => _allowedModule(m) && _mine(m.key);
  bool _editableAction(PermissionModule m, PermissionAction a) => _editableModule(m) && _mine(m.grant(a.key));

  /// Saved set: modules plus only the actions whose module is on, in catalogue order.
  List<String> get _result => [
        for (final g in allPermissionGrants)
          if (_grants.contains(g) && (!g.contains(':') || _grants.contains(g.split(':').first))) g,
      ];

  bool get _dirty {
    final now = _result.toSet();
    final before = _initial.where((g) => !g.contains(':') || _initial.contains(g.split(':').first)).toSet();
    return now.length != before.length || !now.containsAll(before) || _reportAccessDirty;
  }

  void _setModule(PermissionModule m, bool on) => setState(() {
        if (on) {
          _grants.add(m.key);
          // A new module starts with View so its pages can load; other actions stay off.
          final view = m.grant('view');
          if (m.actions.any((a) => a.key == 'view') && _mine(view)) _grants.add(view);
        } else {
          _grants.remove(m.key);
          for (final a in m.actions) {
            _grants.remove(m.grant(a.key));
          }
        }
      });

  void _setSection(PermissionSection s, bool on) => setState(() {
        for (final m in s.modules.where(_editableModule)) {
          if (on) {
            _grants.add(m.key);
            for (final a in m.actions) {
              if (_editableAction(m, a)) _grants.add(m.grant(a.key));
            }
          } else {
            _grants.remove(m.key);
            for (final a in m.actions) {
              _grants.remove(m.grant(a.key));
            }
          }
        }
      });

  void _setActions(PermissionModule m, bool on) => setState(() {
        for (final a in m.actions) {
          if (!_editableAction(m, a)) continue;
          on ? _grants.add(m.grant(a.key)) : _grants.remove(m.grant(a.key));
        }
      });

  Future<void> _save() async {
    final after = _result;
    final added = after.where((g) => !_initial.contains(g)).toList();
    final removed = _initial.where((g) => !after.contains(g) && (!g.contains(':') || _initial.contains(g.split(':').first))).toList();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Apply permission changes?'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${widget.account['fullName']} (${statusLabel('${widget.account['role']}')}) will have ${grantSummary(after)}. '
                  'The change applies to their next request and is recorded in the audit log.'),
              if (added.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Added (${added.length})', style: const TextStyle(fontWeight: FontWeight.w700, color: MilkLinkColors.success)),
                for (final g in added) Text('+ ${grantLabel(g)}'),
              ],
              if (removed.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text('Removed (${removed.length})', style: const TextStyle(fontWeight: FontWeight.w700, color: MilkLinkColors.error)),
                for (final g in removed) Text('− ${grantLabel(g)}'),
              ],
            ]),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Back')),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Apply changes')),
        ],
      ),
    );
    if (ok == true && mounted) {
      final categories = asMaps(_reportCatalog?['categories']);
      final actions = asMaps(_reportCatalog?['actions']);
      Navigator.pop(
        context,
        PermissionEditorResult(
          permissions: after,
          reportAssignments: _reportAccessDirty ? reportAssignmentsToJson(categories, actions, _reportAssignments) : null,
        ),
      );
    }
  }

  Future<void> _cancel() async {
    if (_dirty) {
      final leave = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Discard changes?'),
          content: const Text('The permission changes have not been saved.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Keep editing')),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('Discard')),
          ],
        ),
      );
      if (leave != true) return;
    }
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final size = MediaQuery.sizeOf(context);
    return AlertDialog(
      titlePadding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
      title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('Edit permissions: ${widget.account['fullName']}'),
        const SizedBox(height: 4),
        Text('${statusLabel('${widget.account['role']}')} · ${grantSummary(_result)}', style: theme.textTheme.bodyMedium),
      ]),
      content: SizedBox(
        width: size.width < 760 ? size.width : 720,
        height: size.height * 0.7,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: MilkLinkColors.paleBlue, borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
            child: Text(
              'Module access shows the sidebar tab and its pages. Actions allow operations inside it and only work while the module is on. '
              '${_targetIsStaff ? 'Staff accounts cannot receive User Management or System Settings. ' : ''}'
              'Greyed items are ones you do not hold yourself.',
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView(children: [
              for (final s in permissionSections) _section(s, theme),
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: _cancel, child: const Text('Cancel')),
        FilledButton(onPressed: _dirty ? _save : null, child: const Text('Save changes')),
      ],
    );
  }

  Widget _section(PermissionSection s, ThemeData theme) {
    final editable = s.modules.where(_editableModule).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(
            child: Text(s.title.toUpperCase(),
                style: theme.textTheme.labelMedium?.copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w700, color: MilkLinkColors.heading)),
          ),
          if (editable.isNotEmpty) ...[
            TextButton(onPressed: () => _setSection(s, true), child: const Text('Select all')),
            TextButton(onPressed: () => _setSection(s, false), child: const Text('Clear all')),
          ],
        ]),
        for (final m in s.modules) _module(m, theme),
      ]),
    );
  }

  Widget _module(PermissionModule m, ThemeData theme) {
    if (m.adminOnly && _targetIsStaff) {
      return ListTile(
        dense: true,
        enabled: false,
        leading: const Icon(Icons.lock_outline),
        title: Text(m.label),
        subtitle: const Text('Admin accounts only'),
      );
    }
    if (m.locked) {
      return CheckboxListTile(
        dense: true,
        value: true,
        onChanged: null,
        controlAffinity: ListTileControlAffinity.leading,
        title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: const Text('Always available: every account manages its own sign-in and password'),
      );
    }
    final on = _grants.contains(m.key);
    final canEdit = _editableModule(m);
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      elevation: 0,
      shape: RoundedRectangleBorder(
        side: BorderSide(color: on ? MilkLinkColors.primary.withValues(alpha: 0.4) : MilkLinkColors.cardBorder),
        borderRadius: BorderRadius.circular(MilkLinkRadii.md),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CheckboxListTile(
          dense: true,
          value: on,
          controlAffinity: ListTileControlAffinity.leading,
          onChanged: canEdit ? (v) => _setModule(m, v == true) : null,
          title: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text(on ? 'Module access on' : 'No access', style: theme.textTheme.bodySmall),
          secondary: on && m.actions.length > 1 && canEdit
              ? Wrap(spacing: 0, children: [
                  TextButton(onPressed: () => _setActions(m, true), child: const Text('All actions')),
                  TextButton(onPressed: () => _setActions(m, false), child: const Text('None')),
                ])
              : null,
        ),
        if (on)
          Padding(
            padding: const EdgeInsets.fromLTRB(48, 0, 12, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Actions', style: theme.textTheme.labelSmall?.copyWith(fontWeight: FontWeight.w700)),
              for (final a in m.actions)
                CheckboxListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _grants.contains(m.grant(a.key)),
                  onChanged: _editableAction(m, a)
                      ? (v) => setState(() => v == true ? _grants.add(m.grant(a.key)) : _grants.remove(m.grant(a.key)))
                      : null,
                  title: Row(children: [
                    _ActionChip(a.key),
                    const SizedBox(width: 8),
                    Expanded(child: Text(a.label)),
                  ]),
                ),
            ]),
          ),
        if (m.key == 'reports' && widget.me.isSuperAdmin)
          _reportAccessSection(theme, enabled: on && _grants.contains(m.grant('view'))),
      ]),
    );
  }

  Widget _reportAccessSection(ThemeData theme, {required bool enabled}) {
    final catalog = _reportCatalog;
    if (catalog == null) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(48, 0, 12, 12),
        child: _reportCatalogError == null
            ? const LinearProgressIndicator()
            : ErrorBanner('Report permissions unavailable: $_reportCatalogError'),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(48, 0, 12, 12),
      child: ReportAccessMatrix(
        categories: asMaps(catalog['categories']),
        actions: asMaps(catalog['actions']),
        assignments: _reportAssignments,
        enabled: enabled,
        onChanged: (value) => setState(() => _reportAssignments = value),
      ),
    );
  }
}
