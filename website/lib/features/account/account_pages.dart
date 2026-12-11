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

  /// Member feed: show only one type group (see `_typeGroups`), or all when null.
  String? _typeFilter;

  void _setType(String? key) => setState(() => _typeFilter = key);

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
    if (MemberSite.of(context)) return _memberFeed(context);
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

/// Donor/recipient website: notifications as an activity feed grouped by day.
extension on _NotificationsPageState {
  Widget _memberFeed(BuildContext context) {
    final theme = Theme.of(context);
    final center = _center;
    return PortalPage(
      title: 'Notifications',
      subtitle: 'Updates about your donations, requests, events and account.',
      actions: [
        OutlinedButton.icon(
          onPressed: () async {
            await _readAll();
            if (context.mounted) showMemberToast(context, title: 'All notifications marked as read', icon: Icons.done_all);
          },
          icon: const Icon(Icons.done_all),
          label: const Text('Mark all as read'),
        ),
      ],
      children: [
        ListenableBuilder(
          listenable: Listenable.merge([_q, if (center != null) center]),
          builder: (context, _) {
            final unreadOnly = _q.filters['unreadOnly'] == 'true';
            final unread = center?.unread ?? _q.rows.where((n) => n['readAt'] == null).length;
            final type = _typeFilter;
            final rows = type == null ? _q.rows : _q.rows.where((n) => _typeGroup('${n['type']}') == type).toList();
            final filter = Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              ChoiceChip(label: const Text('All'), selected: !unreadOnly, onSelected: (_) => _q.setFilter('unreadOnly', null)),
              ChoiceChip(label: Text(unread > 0 ? 'Unread ($unread)' : 'Unread'), selected: unreadOnly, onSelected: (_) => _q.setFilter('unreadOnly', 'true')),
              const SizedBox(width: 12),
              for (final g in _typeGroups.entries)
                FilterChip(
                  avatar: Icon(g.value.$2, size: 18),
                  label: Text(g.value.$1),
                  selected: type == g.key,
                  onSelected: (on) => _setType(on ? g.key : null),
                ),
            ]);
            // Status strip: a banner-style summary of what needs attention.
            final strip = MemberCard(
              color: unread > 0 ? MilkLinkColors.paleBlue.withValues(alpha: 0.6) : null,
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
              child: Row(children: [
                Icon(unread > 0 ? Icons.notifications_active_outlined : Icons.check_circle_outline,
                    color: unread > 0 ? MilkLinkColors.primary : MilkLinkColors.success),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    unread > 0 ? 'You have $unread unread notification${unread == 1 ? '' : 's'}. Open one to go to the record it concerns.' : 'You are all caught up.',
                    style: theme.textTheme.bodyMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w500),
                  ),
                ),
              ]),
            );
            if (_q.error != null) return Column(children: [strip, gap, filter, gap, ErrorBanner(_q.error!)]);
            if (_q.loading && _q.rows.isEmpty) return const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator()));
            final groups = <String, List<RecordRow>>{};
            for (final n in rows) {
              groups.putIfAbsent(_dayGroup(parseDate(n['createdAt'])), () => []).add(n);
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              strip,
              gap,
              filter,
              gap,
              if (rows.isEmpty)
                MemberCard(
                  child: EmptyState(
                    type != null
                        ? 'No ${_typeGroups[type]!.$1.toLowerCase()} notifications on this page.'
                        : unreadOnly
                            ? 'You have read every notification.'
                            : 'No notifications yet.',
                    icon: Icons.notifications_none,
                  ),
                )
              else
                for (final g in groups.entries) ...[
                  Text(g.key, style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 10),
                  MemberCard(
                    padding: EdgeInsets.zero,
                    child: Column(children: [
                      for (var i = 0; i < g.value.length; i++) ...[
                        if (i > 0) const Divider(height: 1, indent: 72),
                        _feedItem(context, g.value[i]),
                      ],
                    ]),
                  ),
                  gap,
                ],
              if (_q.page < _q.pages)
                Center(child: OutlinedButton(onPressed: () => _q.setPage(_q.page + 1), child: const Text('Older notifications'))),
              if (_q.page > 1) Center(child: TextButton(onPressed: () => _q.setPage(_q.page - 1), child: const Text('Newer notifications'))),
            ]);
          },
        ),
      ],
    );
  }

  Widget _feedItem(BuildContext context, RecordRow n) {
    final theme = Theme.of(context);
    final unread = n['readAt'] == null;
    return InkWell(
      onTap: () => _open(n),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(
            radius: 20,
            backgroundColor: MilkLinkColors.primary.withValues(alpha: unread ? 0.15 : 0.06),
            child: Icon(notificationIcon('${n['type']}'), color: MilkLinkColors.primary, size: 20),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${n['title']}', style: theme.textTheme.titleSmall?.copyWith(fontWeight: unread ? FontWeight.w700 : FontWeight.w500)),
              if ('${n['body'] ?? ''}'.isNotEmpty) ...[const SizedBox(height: 2), Text('${n['body']}', style: theme.textTheme.bodyMedium)],
              const SizedBox(height: 4),
              Text('${notificationAge(n['createdAt'])} · ${formatDateTime(parseDate(n['createdAt']))}', style: theme.textTheme.bodySmall),
            ]),
          ),
          if (unread) ...[
            const SizedBox(width: 8),
            Container(width: 10, height: 10, margin: const EdgeInsets.only(top: 6), decoration: const BoxDecoration(color: MilkLinkColors.accent, shape: BoxShape.circle)),
            IconButton(
              tooltip: 'Mark as read',
              icon: const Icon(Icons.done, size: 20),
              onPressed: () async {
                try {
                  await _markRead(n);
                  await _q.load();
                  if (context.mounted) showMemberToast(context, title: 'Marked as read', icon: Icons.done);
                } catch (e) {
                  if (context.mounted) showMemberToast(context, title: errorText(e), icon: Icons.error_outline, color: MilkLinkColors.error);
                }
              },
            ),
          ],
        ]),
      ),
    );
  }
}

/// Notification type groups for the page's filter chips: key, label and icon.
const _typeGroups = <String, (String, IconData)>{
  'collection': ('Collections', Icons.local_shipping_outlined),
  'donation': ('Donations', Icons.water_drop_outlined),
  'request': ('Requests', Icons.local_drink_outlined),
  'application': ('Application', Icons.assignment_outlined),
  'event': ('Events and news', Icons.event_outlined),
};

String? _typeGroup(String type) {
  if (type.startsWith('schedule')) return 'collection';
  if (type.startsWith('donation') || type.startsWith('donor')) return 'donation';
  if (type.startsWith('request')) return 'request';
  if (type.startsWith('application')) return 'application';
  if (type.startsWith('event') || type.startsWith('content')) return 'event';
  return null;
}

String _dayGroup(DateTime? d) {
  if (d == null) return 'Earlier';
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Today';
  if (diff == 1) return 'Yesterday';
  if (diff < 7) return 'This week';
  return 'Earlier';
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
      if (!mounted) return;
      setState(() => _success = successMessage);
      if (MemberSite.of(context)) showMemberToast(context, title: successMessage);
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

  /// Member website: which profile section is open.
  int _tab = 0;

  static const _sections = [
    ('Overview', Icons.person_outline),
    ('Contact and updates', Icons.contact_phone_outlined),
    ('Password and security', Icons.lock_outline),
    ('Privacy and consents', Icons.privacy_tip_outlined),
  ];

  /// Donor and recipient website: profile hero, a section menu and one card per section.
  Widget _memberProfile(BuildContext context, AppUser u) {
    final theme = Theme.of(context);
    final wide = MediaQuery.sizeOf(context).width >= Breakpoints.expanded;
    final title = theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700);

    Widget sectionCard(String heading, String intro, List<Widget> children) => MemberCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(heading, style: title),
            const SizedBox(height: 4),
            Text(intro, style: theme.textTheme.bodyMedium),
            const SizedBox(height: 20),
            ...children,
          ]),
        );

    final body = switch (_tab) {
      1 => sectionCard('Contact and updates', 'How the Human Milk Bank reaches you.', [
          Form(
            key: _contactForm,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              FormGrid(maxColumns: 2, children: [
                FormSpan(TextFormField(
                  controller: _contact,
                  decoration: const InputDecoration(labelText: 'Contact number', prefixIcon: Icon(Icons.phone_outlined)),
                  keyboardType: TextInputType.phone,
                  validator: Validators.phone,
                )),
                FormSpan(TextFormField(
                  controller: _email,
                  decoration: const InputDecoration(labelText: 'Email address (optional)', prefixIcon: Icon(Icons.email_outlined)),
                  keyboardType: TextInputType.emailAddress,
                  validator: Validators.optionalEmail,
                )),
              ]),
              const SizedBox(height: 12),
              _saveButton('Save contact details', 'contact', _saveContact),
            ]),
          ),
          const SizedBox(height: 24),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: MilkLinkColors.paleBlue.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              secondary: const Icon(Icons.mark_email_read_outlined, color: MilkLinkColors.primary),
              value: u.emailNotificationsEnabled,
              onChanged: _busy == null ? _toggleEmail : null,
              title: const Text('Email me notifications and updates'),
              subtitle: Text(u.email == null
                  ? 'Add an email address above to receive emails. In-app notifications always stay on.'
                  : 'Optional. In-app notifications always stay on.'),
            ),
          ),
        ]),
      2 => sectionCard('Password and security', 'Keep your account safe. Changing the password signs out your other devices.', [
          Form(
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
          const Divider(height: 40),
          Row(children: [
            const Icon(Icons.devices_outlined, color: MilkLinkColors.primary),
            const SizedBox(width: 12),
            const Expanded(child: Text('Signed in on a shared or lost device? Sign out everywhere.')),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(foregroundColor: MilkLinkColors.error),
              onPressed: _logoutAll,
              icon: const Icon(Icons.logout),
              label: const Text('Sign out on all devices'),
            ),
          ]),
        ]),
      3 => sectionCard('Privacy and consents', 'What you agreed to and when. Contact the milk bank to withdraw a consent.', [
          for (final c in [
            (Icons.gavel_outlined, 'Terms and Conditions', u.termsVersion == null ? 'Not recorded' : 'Version ${u.termsVersion}', u.termsAcceptedAt),
            (Icons.shield_outlined, 'Privacy Notice', u.privacyVersion == null ? 'Not recorded' : 'Version ${u.privacyVersion}', u.privacyAcceptedAt),
            (Icons.email_outlined, 'Email updates', u.emailNotificationsEnabled ? 'Consented' : 'Not consented', u.emailNotificationsEnabled ? u.emailConsentedAt : null),
          ])
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(border: Border.all(color: const Color(0xFFE3EAF4)), borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
                child: Row(children: [
                  CircleAvatar(backgroundColor: MilkLinkColors.primary.withValues(alpha: 0.1), child: Icon(c.$1, color: MilkLinkColors.primary)),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(c.$2, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                      Text(c.$3, style: theme.textTheme.bodySmall),
                    ]),
                  ),
                  if (c.$4 != null) Text('Accepted ${formatDate(c.$4)}', style: theme.textTheme.bodySmall),
                ]),
              ),
            ),
        ]),
      _ => sectionCard('Overview', 'Your MilkLink account at a glance.', [
          MemberGrid(minWidth: 220, maxColumns: 2, gap: 12, children: [
            for (final f in [
              (Icons.badge_outlined, 'Full name', u.fullName),
              (Icons.alternate_email, 'Username', u.username),
              (Icons.phone_outlined, 'Contact number', u.contactNumber ?? 'Not set'),
              (Icons.email_outlined, 'Email address', u.email ?? 'Not set'),
            ])
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: MilkLinkColors.paleBlue.withValues(alpha: 0.45), borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
                child: Row(children: [
                  Icon(f.$1, color: MilkLinkColors.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(f.$2, style: theme.textTheme.bodySmall),
                      Text(f.$3, style: theme.textTheme.titleSmall?.copyWith(color: MilkLinkColors.heading), overflow: TextOverflow.ellipsis),
                    ]),
                  ),
                ]),
              ),
          ]),
          const SizedBox(height: 24),
          Text('Quick links', style: theme.textTheme.titleMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          MemberGrid(minWidth: 180, maxColumns: 3, gap: 12, children: [
            for (final m in [
              Modules.myApplication,
              Modules.mySchedule,
              Modules.myDonations,
              Modules.requestMilk,
              Modules.myRequests,
              Modules.myEvents,
              Modules.notifications,
            ].where((m) => m.visibleTo(u)))
              MemberCard(
                onTap: () => milkLinkGo(context, m.path),
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Icon(m.icon, color: MilkLinkColors.primary),
                  const SizedBox(width: 10),
                  Expanded(child: Text(m.label, style: const TextStyle(fontWeight: FontWeight.w600))),
                  const Icon(Icons.chevron_right, size: 18),
                ]),
              ),
          ]),
        ]),
    };

    final menu = wide
        ? MemberCard(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(children: [
              for (var i = 0; i < _sections.length; i++)
                ListTile(
                  selected: _tab == i,
                  selectedTileColor: MilkLinkColors.paleBlue,
                  selectedColor: MilkLinkColors.primary,
                  leading: Icon(_sections[i].$2),
                  title: Text(_sections[i].$1, style: TextStyle(fontWeight: _tab == i ? FontWeight.w700 : FontWeight.w500)),
                  onTap: () => setState(() => _tab = i),
                ),
            ]),
          )
        : Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < _sections.length; i++)
              ChoiceChip(avatar: Icon(_sections[i].$2, size: 18), label: Text(_sections[i].$1), selected: _tab == i, onSelected: (_) => setState(() => _tab = i)),
          ]);

    return PortalPage(
      title: 'My Profile',
      subtitle: 'Your account details, contact information, security and consents.',
      children: [
        if (_error != null) ...[ErrorBanner(_error!), gap],
        // Profile hero.
        Container(
          padding: const EdgeInsets.all(MilkLinkSpacing.xl),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(MilkLinkRadii.xl),
            gradient: const LinearGradient(colors: [MilkLinkColors.primary, MilkLinkColors.secondary]),
          ),
          child: Wrap(spacing: 24, runSpacing: 16, crossAxisAlignment: WrapCrossAlignment.center, children: [
            CircleAvatar(
              radius: 44,
              backgroundColor: Colors.white,
              child: Text(u.fullName.isEmpty ? '?' : u.fullName[0],
                  style: const TextStyle(color: MilkLinkColors.primary, fontSize: 36, fontWeight: FontWeight.w700)),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Text(u.fullName, style: theme.textTheme.headlineSmall?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Text('${portalOf(u) == Portal.donor ? 'Milk donor' : 'Recipient family'} · @${u.username}',
                  style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(14)),
                child: Text('Account ${statusLabel(u.accountStatus).toLowerCase()}',
                    style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 12)),
              ),
            ]),
          ]),
        ),
        const SizedBox(height: MilkLinkSpacing.xl),
        if (wide)
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 280, child: menu),
            const SizedBox(width: MilkLinkSpacing.lg),
            Expanded(child: body),
          ])
        else ...[
          menu,
          gap,
          body,
        ],
      ],
    );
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
        if (MemberSite.of(context)) return _memberProfile(context, u);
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
                  ('Terms and Conditions', '${u.termsVersion ?? '—'} accepted ${formatDateTime(u.termsAcceptedAt)}'),
                  ('Privacy Notice', '${u.privacyVersion ?? '—'} accepted ${formatDateTime(u.privacyAcceptedAt)}'),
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
