import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../components/filter_toolbar.dart';
import '../../components/layout.dart';
import '../../components/paged_query.dart';
import '../../components/portal_table.dart';
import '../../components/records.dart';

// ============================================================ notifications

/// The user's notifications. Opening one marks it read and goes to its record.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late final PagedQuery _q = PagedQuery(api: widget.auth.api, path: '/notifications')..load();
  NotificationCenter? get _center => widget.auth.notifications;

  @override
  void initState() {
    super.initState();
    // A notice that arrives while the page is open appears without a manual refresh.
    _center?.addListener(_q.load);
  }

  @override
  void dispose() {
    _center?.removeListener(_q.load);
    _q.dispose();
    super.dispose();
  }

  Future<void> _markRead(RecordRow n) async {
    final center = _center;
    if (center != null) {
      await center.markRead('${n['_id']}');
    } else {
      await widget.auth.api.patch('/notifications/${n['_id']}/read');
    }
  }

  Future<void> _open(RecordRow n) async {
    if (n['readAt'] == null) {
      try {
        await _markRead(n);
      } catch (_) {
        // Opening still works when marking fails.
      }
    }
    if (!mounted) return;
    final route = notificationRoute(n, user: widget.auth.user);
    if (route != null) {
      milkLinkGo(context, route);
    } else {
      await _q.load();
    }
  }

  Future<void> _readAll() async {
    try {
      final center = _center;
      if (center != null) {
        await center.markAllRead();
      } else {
        await widget.auth.api.patch('/notifications/read-all');
      }
      await _q.load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  Future<void> _readSelected(List<RecordRow> rows) async {
    for (final n in rows.where((n) => n['readAt'] == null)) {
      try {
        await _markRead(n);
      } catch (_) {
        // The rest are still marked.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final bold = Theme.of(context).textTheme.titleSmall;
    return PortalPage(
      title: 'Notifications',
      subtitle: 'Updates about your records. Open one to go to the record it concerns.',
      actions: [OutlinedButton.icon(onPressed: _readAll, icon: const Icon(Icons.done_all), label: const Text('Mark all read'))],
      children: [
        FilterToolbar(
          query: _q,
          showSearch: false,
          filters: const [FilterOption('unreadOnly', 'Show', ['true'], labels: {'true': 'Unread only'})],
        ),
        PortalTable(
          query: _q,
          emptyMessage: 'No notifications.',
          onRowTap: _open,
          columns: [
            TableCol('', (r) => Icon(r['readAt'] == null ? Icons.circle : Icons.circle_outlined, size: 10, color: r['readAt'] == null ? MilkLinkColors.primary : null),
                text: (r) => r['readAt'] == null ? 'Unread' : 'Read'),
            TableCol('Notification', (r) {
              final unread = r['readAt'] == null;
              return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${r['title']}', style: unread ? bold : null),
                if ((r['body'] ?? '').toString().isNotEmpty) Text('${r['body']}', maxLines: 2, overflow: TextOverflow.ellipsis),
              ]);
            }, flex: 8, text: (r) => '${r['title']}'),
            TableCol('Received', (r) => Text(when(r['createdAt'])), flex: 2, text: (r) => when(r['createdAt'])),
          ],
          rowActions: [
            RowAction('Open', Icons.open_in_new, _open),
            RowAction('Mark read', Icons.done, (r) async {
              try {
                await _markRead(r);
                await _q.load();
              } catch (e) {
                if (mounted) showSnack(this.context, errorText(e));
              }
            }, visible: (r) => r['readAt'] == null),
          ],
          bulkActions: [BulkAction('Mark read', Icons.done_all, _readSelected)],
        ),
      ],
    );
  }
}

// ============================================================ account settings

/// The signed-in user's account: details, contact, email consent, password,
/// recorded consents and sessions.
class AccountSettingsPage extends StatefulWidget {
  const AccountSettingsPage({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AccountSettingsPage> createState() => _AccountSettingsPageState();
}

class _AccountSettingsPageState extends State<AccountSettingsPage> {
  final _contactForm = GlobalKey<FormState>();
  late final _email = TextEditingController(text: widget.auth.user!.email ?? '');
  late final _contact = TextEditingController(text: widget.auth.user!.contactNumber ?? '');

  final _pwForm = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  String? _busy; // which section is saving
  String? _error;
  String? _success;

  @override
  void dispose() {
    for (final c in [_email, _contact, _current, _next, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(String section, Future<void> Function() action, String successMessage) async {
    setState(() {
      _busy = section;
      _error = null;
      _success = null;
    });
    try {
      await action();
      if (mounted) setState(() => _success = successMessage);
    } catch (e) {
      if (mounted) setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _busy = null);
    }
  }

  Future<void> _patchMe(Map<String, dynamic> body) async {
    final result = await widget.auth.api.patch('/account/me', body: body);
    widget.auth.updateUser(mapOf(result.data));
  }

  Future<void> _saveContact() async {
    if (!_contactForm.currentState!.validate()) return;
    await _run('contact', () => _patchMe({'email': _email.text.trim(), 'contactNumber': _contact.text.trim()}), 'Contact details saved.');
  }

  Future<void> _toggleEmail(bool enabled) =>
      _run('email', () => _patchMe({'emailNotifications': enabled}), enabled ? 'Email updates turned on.' : 'Email updates turned off.');

  Future<void> _changePassword() async {
    if (!_pwForm.currentState!.validate()) return;
    await _run('password', () async {
      await widget.auth.changePassword(_current.text, _next.text);
      _current.clear();
      _next.clear();
      _confirm.clear();
    }, 'Password changed. Other devices were signed out.');
  }

  Future<void> _logoutAll() async {
    final ok = await confirmDialog(context, title: 'Sign out everywhere?', message: 'This signs you out on every device, including this one.', confirm: 'Sign out');
    if (!ok || !mounted) return;
    // Website: land on the public page (not the login modal) after signing out.
    milkLinkGo(context, '/');
    await widget.auth.logout(allDevices: true);
  }

  Widget _saveButton(String label, String section, VoidCallback onPressed) => Align(
        alignment: Alignment.centerLeft,
        child: FilledButton(
          onPressed: _busy == null ? onPressed : null,
          child: _busy == section ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(label),
        ),
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) {
        final u = widget.auth.user;
        if (u == null) return const SizedBox.shrink();
        return PortalPage(
          title: 'Account Settings',
          subtitle: 'Your MilkLink login, contact details and consents.',
          children: [
            if (_error != null) ...[ErrorBanner(_error!), gap],
            if (_success != null) ...[InfoBanner(_success!, icon: Icons.check_circle_outline), gap],
            PanelRow(children: [
              Panel(
                title: 'Account details',
                trailing: StatusBadge(u.accountStatus),
                child: FieldList([
                  ('Name', u.fullName),
                  ('Username', u.username),
                  ('Role', statusLabel(u.role)),
                  if (u.isStaff) ('Permissions', u.permissions.map((p) => permissionLabels[p] ?? p).join(', ')),
                  if (u.facilities.isNotEmpty) ('Facilities', u.facilities.join(', ')),
                  if (u.outposts.isNotEmpty) ('Outposts', u.outposts.join(', ')),
                ]),
              ),
              Panel(
                title: 'Consents',
                child: FieldList([
                  ('Terms and Conditions', '${u.termsVersion ?? 'â€”'} accepted ${formatDateTime(u.termsAcceptedAt)}'),
                  ('Privacy Notice', '${u.privacyVersion ?? 'â€”'} accepted ${formatDateTime(u.privacyAcceptedAt)}'),
                  ('Email updates', u.emailNotificationsEnabled ? 'Consented ${formatDateTime(u.emailConsentedAt)}' : 'Not consented'),
                ], minColumnWidth: 320),
              ),
            ]),
            gap,
            PanelRow(children: [
              Panel(
                title: 'Contact details',
                child: Form(
                  key: _contactForm,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    FormGrid(maxColumns: 2, children: [
                      FormSpan(TextFormField(
                        controller: _contact,
                        decoration: const InputDecoration(labelText: 'Contact number'),
                        keyboardType: TextInputType.phone,
                        validator: Validators.phone,
                      )),
                      FormSpan(TextFormField(
                        controller: _email,
                        decoration: const InputDecoration(labelText: 'Email address (optional)'),
                        keyboardType: TextInputType.emailAddress,
                        validator: Validators.optionalEmail,
                      )),
                    ]),
                    const SizedBox(height: 12),
                    _saveButton('Save contact details', 'contact', _saveContact),
                    const Divider(height: 32),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      value: u.emailNotificationsEnabled,
                      onChanged: _busy == null ? _toggleEmail : null,
                      title: const Text('I agree to receive email notifications and updates from MilkLink.'),
                      subtitle: Text(u.email == null
                          ? 'Optional. Add an email address above to receive emails. In-app notifications always stay on.'
                          : 'Optional. In-app notifications always stay on.'),
                    ),
                  ]),
                ),
              ),
              Panel(
                title: 'Change password',
                child: Form(
                  key: _pwForm,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    PasswordField(controller: _current, label: 'Current password', validator: (v) => Validators.required(v, 'Current password')),
                    const SizedBox(height: 12),
                    PasswordField(
                      controller: _next,
                      label: 'New password',
                      validator: (v) {
                        final p = Validators.passwordProblems(v ?? '', username: u.username);
                        return p.isEmpty ? null : 'Needs: ${p.join(', ')}';
                      },
                    ),
                    const SizedBox(height: 12),
                    PasswordField(controller: _confirm, label: 'Confirm new password', validator: (v) => v == _next.text ? null : 'Passwords do not match'),
                    const SizedBox(height: 12),
                    _saveButton('Change password', 'password', _changePassword),
                  ]),
                ),
              ),
            ]),
            gap,
            Panel(
              title: 'Sessions',
              child: Align(
                alignment: Alignment.centerLeft,
                child: OutlinedButton.icon(onPressed: _logoutAll, icon: const Icon(Icons.logout), label: const Text('Sign out on all devices')),
              ),
            ),
          ],
        );
      },
    );
  }
}
