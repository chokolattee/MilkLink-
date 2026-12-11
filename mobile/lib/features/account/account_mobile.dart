import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import '../staff/recipient_records.dart' show WebsiteNote;

// ------------------------------------------------------------ Notifications

class NotificationsMobile extends StatefulWidget {
  const NotificationsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NotificationsMobile> createState() => _NotificationsMobileState();
}

class _NotificationsMobileState extends State<NotificationsMobile> {
  late final MobileListQuery _q = MobileListQuery.get(widget.auth.api, '/notifications', pageSize: 30);

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _open(Map<String, dynamic> n) async {
    if (n['readAt'] == null) {
      try {
        final center = widget.auth.notifications;
        if (center != null) {
          await center.markRead('${n['_id']}');
        } else {
          await widget.auth.api.patch('/notifications/${n['_id']}/read');
        }
      } catch (_) {
        // Opening still works offline.
      }
    }
    if (!mounted) return;
    final route = notificationRoute(n, user: widget.auth.user);
    if (route != null) {
      milkLinkGo(context, route);
    } else {
      await _q.refresh();
    }
  }

  Future<void> _readAll() async {
    final center = widget.auth.notifications;
    await runAction(
      context,
      () => center != null ? center.markAllRead() : widget.auth.api.patch('/notifications/read-all'),
      'All notifications marked as read.',
      reload: _q.refresh,
    );
  }

  @override
  Widget build(BuildContext context) {
    return RecordList(
      query: _q,
      emptyMessage: 'No notifications.',
      emptyIcon: Icons.notifications_none,
      filters: const [
        MobileFilter('unreadOnly', 'Show', ['true'], labels: {'true': 'Unread only'}),
      ],
      header: [
        Inset(Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(onPressed: _readAll, icon: const Icon(Icons.done_all), label: const Text('Mark all read')),
        )),
      ],
      itemBuilder: (context, n) {
        final unread = n['readAt'] == null;
        return RecordCard(
          title: '${n['title']}',
          subtitle: unread ? 'Unread' : null,
          leading: Icon(unread ? Icons.circle : Icons.circle_outlined,
              size: 12, color: unread ? Theme.of(context).colorScheme.primary : null, semanticLabel: unread ? 'Unread' : 'Read'),
          lines: [
            if ('${n['body'] ?? ''}'.isNotEmpty) (Icons.notes, '${n['body']}'),
            (Icons.schedule, when(n['createdAt'])),
          ],
          onTap: () => _open(n),
        );
      },
    );
  }
}

// ----------------------------------------------------------------- Sync

/// Items recorded offline on this phone and their sync state.
class SyncMobile extends StatefulWidget {
  const SyncMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SyncMobile> createState() => _SyncMobileState();
}

class _SyncMobileState extends State<SyncMobile> {
  OfflineQueue? get _q => widget.auth.offline;

  @override
  void initState() {
    super.initState();
    _q?.addListener(_changed);
  }

  @override
  void dispose() {
    _q?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _discard(QueuedAction i) async {
    final ok = await showConfirmSheet(context,
        title: 'Discard this item?',
        message: '"${i.label}" will be removed from this phone and will not be sent. This cannot be undone.',
        confirm: 'Discard',
        destructive: true);
    if (ok) await _q!.discard(i.id);
  }

  @override
  Widget build(BuildContext context) {
    final q = _q;
    if (q == null) return const EmptyState('Offline sync is not available.', icon: Icons.cloud_off_outlined);
    final items = q.items.reversed.toList();
    return ListView(padding: const EdgeInsets.only(top: 6, bottom: 96), children: [
      const Inset(InfoBanner('Records saved while offline are sent automatically when the connection returns. '
          'Each one is sent with its own key, so it is never recorded twice.')),
      Inset(FilledButton.icon(
        style: wideButton,
        onPressed: q.busy ? null : () => q.syncNow(force: true),
        icon: const Icon(Icons.sync),
        label: Text(q.busy ? 'Syncingâ€¦' : 'Sync now'),
      )),
      if (items.isEmpty) const EmptyState('Nothing waiting on this phone.', icon: Icons.cloud_done_outlined),
      for (final i in items)
        RecordCard(
          title: i.label,
          status: syncStatusLabels[i.status],
          lines: [
            (Icons.save_outlined, 'Saved ${formatDateTime(i.createdAt.toLocal())}'),
            if (i.attempts > 0) (Icons.repeat, '${i.attempts} attempt(s)'),
            if (i.status == SyncStatus.pendingSync && i.nextAttemptAt != null)
              (Icons.schedule, 'Next try ${formatDateTime(i.nextAttemptAt!.toLocal())}'),
            if (i.lastError != null && i.status != SyncStatus.synced) (Icons.error_outline, i.lastError!),
            if (i.status == SyncStatus.requiresReview)
              (Icons.rate_review_outlined, 'The server data changed since this was recorded. Check the record, then retry or discard.'),
          ],
          onActions: i.status == SyncStatus.syncing || i.status == SyncStatus.synced
              ? null
              : () async {
                  final choice = await showActionSheet<String>(context, title: i.label, actions: [
                    if (i.status == SyncStatus.syncFailed || i.status == SyncStatus.requiresReview)
                      const SheetAction('retry', 'Retry', Icons.refresh),
                    const SheetAction('discard', 'Discard', Icons.delete_outline, destructive: true),
                  ]);
                  if (choice == 'retry') await q.retry(i.id);
                  if (choice == 'discard') await _discard(i);
                },
        ),
    ]);
  }
}

// ----------------------------------------------------------------- News

/// Published announcements, articles and events for the signed-in user's audience.
class NewsMobile extends StatefulWidget {
  const NewsMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NewsMobile> createState() => _NewsMobileState();
}

class _NewsMobileState extends State<NewsMobile> {
  String _type = 'announcements';
  late MobileListQuery _q = _query();

  MobileListQuery _query() => MobileListQuery.get(widget.auth.api, '/content/$_type');

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  void _switch(String type) {
    if (type == _type) return;
    final old = _q;
    setState(() {
      _type = type;
      _q = _query();
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => old.dispose());
  }

  Future<void> _toggleRegistration(Map<String, dynamic> e) async {
    final registered = e['registered'] == true;
    await runAction(
      context,
      () => widget.auth.api.post('/content/events/${e['_id']}/${registered ? 'unregister' : 'register'}'),
      registered ? 'Registration cancelled.' : 'You are registered.',
      reload: _q.refresh,
    );
  }

  void _open(Map<String, dynamic> item) {
    final type = _type;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.8,
        maxChildSize: 0.95,
        builder: (_, controller) => ListView(controller: controller, padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 0, MilkLinkSpacing.md, MilkLinkSpacing.lg), children: [
          ContentCover(coverUrl(item), height: 200),
          const SizedBox(height: 12),
          Text('${item['title']}', style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 4),
          if (type == 'events') ...[
            Text(eventWhen(item), style: const TextStyle(fontWeight: FontWeight.w600)),
            Text(eventCapacity(item)),
            if (item['registrationDeadline'] != null) Text('Register by ${day(item['registrationDeadline'])}'),
          ] else
            Text(day(item['publicationDate'] ?? item['createdAt']), style: Theme.of(ctx).textTheme.bodySmall),
          const SizedBox(height: 12),
          SelectableText('${item['content'] ?? item['description'] ?? ''}'),
          if (type == 'events') ...[
            const SizedBox(height: 16),
            FilledButton(
              style: wideButton,
              onPressed: () {
                Navigator.pop(ctx);
                _toggleRegistration(item);
              },
              child: Text(item['registered'] == true ? 'Cancel registration' : 'Register'),
            ),
          ],
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, 0),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: contentTypes.entries.map((e) => ButtonSegment(value: e.key, label: Text(e.value))).toList(),
            selected: {_type},
            onSelectionChanged: (s) => _switch(s.first),
          ),
        ),
      ),
      Expanded(
        child: RecordList(
          key: ValueKey(_type),
          query: _q,
          emptyMessage: 'Nothing here yet.',
          emptyIcon: Icons.campaign_outlined,
          itemBuilder: (context, item) => RecordCard(
            title: '${item['title']}',
            status: _type == 'events' && item['registered'] == true ? 'Registered' : null,
            lines: _type == 'events'
                ? [(Icons.event, eventWhen(item)), (Icons.groups_outlined, eventCapacity(item))]
                : [(Icons.calendar_today_outlined, day(item['publicationDate'] ?? item['createdAt']))],
            onTap: () => _open(item),
          ),
        ),
      ),
    ]);
  }
}

// --------------------------------------------------------------- Account

class AccountMobile extends StatefulWidget {
  const AccountMobile({super.key, required this.auth});
  final AuthController auth;

  @override
  State<AccountMobile> createState() => _AccountMobileState();
}

class _AccountMobileState extends State<AccountMobile> {
  final _contactForm = GlobalKey<FormState>();
  late final TextEditingController _email = TextEditingController(text: widget.auth.user?.email ?? '');
  late final TextEditingController _contact = TextEditingController(text: widget.auth.user?.contactNumber ?? '');

  final _pwForm = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();

  String? _busy; // which section is saving

  @override
  void dispose() {
    for (final c in [_email, _contact, _current, _next, _confirm]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _run(String section, Future<void> Function() action, String done) async {
    setState(() => _busy = section);
    await runAction(context, action, done);
    if (mounted) setState(() => _busy = null);
  }

  Future<void> _patchMe(Map<String, dynamic> body) async {
    final result = await widget.auth.api.patch('/account/me', body: body);
    widget.auth.updateUser(result.data as Map<String, dynamic>);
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
    final ok = await showConfirmSheet(context,
        title: 'Sign out everywhere?', message: 'This signs you out on every device, including this phone.', confirm: 'Sign out', destructive: true);
    if (ok) await widget.auth.logout(allDevices: true);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.auth,
      builder: (context, _) {
        final u = widget.auth.user;
        if (u == null) return const SizedBox.shrink();
        return ListView(padding: const EdgeInsets.only(top: 6, bottom: 96), children: [
          SectionCard(
            title: 'Account details',
            child: FactList([
              ('Name', u.fullName),
              ('Username', u.username),
              ('Role', u.role),
              ('Status', statusLabel(u.accountStatus)),
              if (u.isStaff) ('Permissions', u.permissions.map((p) => permissionLabels[p] ?? p).join(', ')),
              if (u.facilities.isNotEmpty) ('Facilities', u.facilities.join(', ')),
              if (u.outposts.isNotEmpty) ('Outposts', u.outposts.join(', ')),
            ]),
          ),
          SectionCard(
            title: 'Contact details',
            child: Form(
              key: _contactForm,
              child: Column(children: [
                TextFormField(
                  controller: _contact,
                  decoration: const InputDecoration(labelText: 'Contact number'),
                  keyboardType: TextInputType.phone,
                  autofillHints: const [AutofillHints.telephoneNumber],
                  validator: Validators.phone,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _email,
                  decoration: const InputDecoration(labelText: 'Email address (optional)'),
                  keyboardType: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  validator: Validators.optionalEmail,
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: wideButton,
                  onPressed: _busy == null ? _saveContact : null,
                  child: Text(_busy == 'contact' ? 'Savingâ€¦' : 'Save contact details'),
                ),
              ]),
            ),
          ),
          SectionCard(
            title: 'Notifications',
            child: SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: u.emailNotificationsEnabled,
              onChanged: _busy == null ? _toggleEmail : null,
              title: const Text('I agree to receive email notifications and updates from MilkLink.'),
              subtitle: Text(u.email == null
                  ? 'Optional. Add an email address above to receive emails. In-app notifications always stay on.'
                  : 'Optional. In-app notifications always stay on.'),
            ),
          ),
          SectionCard(
            title: 'Change password',
            child: Form(
              key: _pwForm,
              child: Column(children: [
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
                FilledButton(
                  style: wideButton,
                  onPressed: _busy == null ? _changePassword : null,
                  child: Text(_busy == 'password' ? 'Changingâ€¦' : 'Change password'),
                ),
              ]),
            ),
          ),
          SectionCard(
            title: 'Consents',
            child: FactList([
              ('Terms and Conditions', '${u.termsVersion ?? '-'} accepted ${formatDateTime(u.termsAcceptedAt)}'),
              ('Privacy Notice', '${u.privacyVersion ?? '-'} accepted ${formatDateTime(u.privacyAcceptedAt)}'),
              ('Email updates', u.emailNotificationsEnabled ? 'Consented ${formatDateTime(u.emailConsentedAt)}' : 'Not consented'),
            ]),
          ),
          Inset(OutlinedButton.icon(style: wideOutlined, onPressed: _logoutAll, icon: const Icon(Icons.logout), label: const Text('Sign out on all devices'))),
        ]);
      },
    );
  }
}

// ------------------------------------------------------- Website-only pages

/// Shown when a link (for example from a notification) points at a page that
/// only the website has, such as reports or user management.
class WebsiteOnlyMobile extends StatelessWidget {
  const WebsiteOnlyMobile({super.key, required this.module});
  final MilkModule module;

  @override
  Widget build(BuildContext context) {
    return ListView(padding: const EdgeInsets.only(top: 6), children: [
      StatusCard(
        title: module.label,
        message: '${module.label} is available on the MilkLink website. Sign in there on a computer to use it.',
        icon: Icons.desktop_windows_outlined,
      ),
      const WebsiteNote('Desktop work such as reports, user and account management, content and storage facilities stays on the website.'),
      Inset(OutlinedButton(style: wideOutlined, onPressed: () => milkLinkGo(context, Modules.home.path), child: const Text('Back to home'))),
    ]);
  }
}
