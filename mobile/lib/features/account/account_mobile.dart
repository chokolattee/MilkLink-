import 'dart:async';

import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/cards.dart';
import '../../components/mobile_dialogs.dart';
import '../../components/mobile_records.dart';
import '../../components/record_list.dart';
import '../content/content_reader_mobile.dart' show openContentDetail;
import '../staff/profile_scan_mobile.dart';
import '../staff/recipient_records.dart' show WebsiteNote;
import 'edit_profile_mobile.dart';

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
        label: Text(q.busy ? 'Syncing…' : 'Sync now'),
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

  /// Full-screen page over this list; the selected type and list stay as they were.
  /// (Event registration on that page is for donors and recipients, not staff accounts.)
  void _open(Map<String, dynamic> item) => openContentDetail(context, _type, item, onReturn: _q.refresh);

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
  /// The open QR sheet's context, so leaving this screen also closes it and
  /// the QR code returns to hidden.
  BuildContext? _qrSheet;

  /// How long the QR code stays on screen before it hides itself.
  static const _qrTimeout = Duration(seconds: 60);

  Future<void> _showQr() async {
    final timer = Timer(_qrTimeout, () {
      final sheet = _qrSheet;
      if (sheet != null && sheet.mounted) Navigator.of(sheet).pop();
    });
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        _qrSheet = sheet;
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              ProfileQrCard(api: widget.auth.api),
              const SizedBox(height: 8),
              Text('Hides automatically after ${_qrTimeout.inSeconds} seconds.',
                  textAlign: TextAlign.center, style: Theme.of(sheet).textTheme.bodySmall),
              const SizedBox(height: 12),
              FilledButton(style: wideButton, onPressed: () => Navigator.pop(sheet), child: const Text('Hide QR Code')),
            ]),
          ),
        );
      },
    );
    timer.cancel();
    _qrSheet = null;
  }

  @override
  void dispose() {
    final sheet = _qrSheet;
    // Pop after this frame: the navigator is locked while the screen is torn down.
    if (sheet != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (sheet.mounted) Navigator.of(sheet).pop();
      });
    }
    super.dispose();
  }

  late final ProfileApi _profiles = ProfileApi(widget.auth);
  late Future<AccountProfile> _profile = _profiles.load();

  String? _busy; // which section is saving

  Future<void> _editProfile() async {
    if (await openEditProfile(context, widget.auth) && mounted) setState(() => _profile = _profiles.load());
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

  Future<void> _toggleEmail(bool enabled) =>
      _run('email', () => _patchMe({'emailNotifications': enabled}), enabled ? 'Email updates turned on.' : 'Email updates turned off.');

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
            title: 'Profile',
            child: FutureBuilder<AccountProfile>(
              future: _profile,
              builder: (context, snap) {
                final address = snap.data?.addressLine ?? '';
                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    ProfileAvatar(api: widget.auth.api, user: u, radius: 32),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(u.fullName, style: Theme.of(context).textTheme.titleMedium),
                        Text('@${u.username}', style: Theme.of(context).textTheme.bodySmall),
                      ]),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  FactList([
                    ('Email address', u.email ?? 'Not provided'),
                    ('Mobile number', u.contactNumber),
                    if (snap.data?.addressEditable ?? false) ('Address', address.isEmpty ? null : address),
                    if (snap.hasError) ('Address', 'Could not load. Pull to refresh or open Edit profile.'),
                  ]),
                  FilledButton.icon(style: wideButton, onPressed: _editProfile, icon: const Icon(Icons.edit_outlined), label: const Text('Edit profile')),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    style: wideOutlined,
                    onPressed: () => openChangePassword(context, widget.auth),
                    icon: const Icon(Icons.lock_outline),
                    label: const Text('Change password'),
                  ),
                ]);
              },
            ),
          ),
          // Donor and recipient profile QR code (a random token only). Hidden by
          // default: it is fetched and shown only after an explicit tap, in a
          // sheet that discards it when closed.
          if (u.isDonor || u.isRecipient)
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              onPressed: _showQr,
              icon: const Icon(Icons.qr_code_2),
              label: const Text('View My QR Code'),
            )),
          // Staff who may view donor or recipient records, or milk batches, can scan those codes.
          if (ProfileScanMobile.allowed(u))
            Inset(OutlinedButton.icon(
              style: wideOutlined,
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => ProfileScanMobile(auth: widget.auth))),
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('Scan a profile or batch QR code'),
            )),
          SectionCard(
            title: 'Account details',
            child: FactList([
              ('Role', u.role),
              ('Status', statusLabel(u.accountStatus)),
              if (u.isStaffAccount) ('Permissions', u.role == 'SuperAdmin' ? 'Full System Access' : grantSummary(u.permissions)),
              if (u.facilities.isNotEmpty) ('Facilities', u.facilities.join(', ')),
              if (u.outposts.isNotEmpty) ('Outposts', u.outposts.join(', ')),
            ]),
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
