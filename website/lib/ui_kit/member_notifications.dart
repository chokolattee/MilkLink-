import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'member_site.dart';
import 'theme.dart';
import 'widgets.dart';

/// Donor and recipient website notification UI: the header bell with its
/// dropdown (wide windows) or slide-over panel (narrow windows), corner
/// toasts, and the site-wide unread banner. Staff keep [NotificationBell].

/// Icon for a notification, from its `type` (e.g. `schedule.confirmed`).
IconData notificationIcon(String type) {
  if (type.startsWith('schedule')) return Icons.local_shipping_outlined;
  if (type.startsWith('donation') || type.startsWith('donor')) return Icons.water_drop_outlined;
  if (type.startsWith('request')) return Icons.local_drink_outlined;
  if (type.startsWith('application')) return Icons.assignment_outlined;
  if (type.startsWith('event') || type.startsWith('content')) return Icons.event_outlined;
  return Icons.notifications_outlined;
}

/// Short relative time for feeds: "Just now", "5 min ago", "3 h ago", or the date.
String notificationAge(dynamic raw) {
  final d = parseDate(raw);
  if (d == null) return '';
  final diff = DateTime.now().difference(d);
  if (diff.inMinutes < 1) return 'Just now';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  if (diff.inDays < 7) return '${diff.inDays} d ago';
  return formatDate(d);
}

/// A small toast in the bottom-right corner that disappears by itself.
void showMemberToast(
  BuildContext context, {
  required String title,
  String? body,
  IconData icon = Icons.check_circle_outline,
  Color color = MilkLinkColors.primary,
  String? actionLabel,
  VoidCallback? onAction,
}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  final width = MediaQuery.sizeOf(context).width;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      width: width < 480 ? null : 380,
      backgroundColor: Colors.white,
      elevation: 6,
      duration: const Duration(seconds: 5),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        side: const BorderSide(color: MilkLinkColors.cardBorder),
      ),
      content: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Container(width: 4, height: 40, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(2))),
        const SizedBox(width: 12),
        Icon(icon, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: const TextStyle(color: MilkLinkColors.heading, fontWeight: FontWeight.w600)),
            if (body != null && body.isNotEmpty)
              Text(body, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: MilkLinkColors.text, fontSize: 13)),
          ]),
        ),
      ]),
      action: actionLabel == null || onAction == null ? null : SnackBarAction(label: actionLabel, textColor: MilkLinkColors.primary, onPressed: onAction),
    ));
}

/// Marks a notice read (through the live centre when there is one), then opens its record.
Future<void> openNotification(BuildContext context, AuthController auth, Map<String, dynamic> n) async {
  if (n['readAt'] == null) {
    try {
      final center = auth.notifications;
      if (center != null) {
        await center.markRead('${n['_id']}');
      } else {
        await auth.api.patch('/notifications/${n['_id']}/read');
      }
    } catch (_) {
      // Opening still works when marking fails.
    }
  }
  if (!context.mounted) return;
  final route = notificationRoute(n, user: auth.user);
  milkLinkGo(context, route ?? Modules.notifications.path);
}

/// Header bell with the unread badge. Opens the recent-activity panel and
/// shows a toast when a notice arrives live.
class MemberNotificationBell extends StatefulWidget {
  const MemberNotificationBell({super.key, required this.auth});
  final AuthController auth;

  @override
  State<MemberNotificationBell> createState() => _MemberNotificationBellState();
}

class _MemberNotificationBellState extends State<MemberNotificationBell> {
  NotificationCenter? get _center => widget.auth.notifications;

  @override
  void initState() {
    super.initState();
    _center?.addListener(_changed);
  }

  @override
  void dispose() {
    _center?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    final latest = _center?.takeLatest();
    if (latest != null) {
      showMemberToast(
        context,
        title: '${latest['title']}',
        body: '${latest['body'] ?? ''}',
        icon: notificationIcon('${latest['type']}'),
        actionLabel: 'Open',
        onAction: () => openNotification(context, widget.auth, latest),
      );
    }
  }

  void _openPanel() {
    final compact = MediaQuery.sizeOf(context).width < Breakpoints.expanded;
    final gutter = memberGutter(context);
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close notifications',
      barrierColor: compact ? Colors.black38 : Colors.black12,
      transitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (ctx, _, __) {
        final panel = _NotificationPanel(auth: widget.auth, compact: compact);
        if (compact) {
          // Slide-over drawer from the right.
          return Align(
            alignment: Alignment.centerRight,
            child: SizedBox(width: MediaQuery.sizeOf(ctx).width.clamp(0, 400).toDouble(), height: double.infinity, child: panel),
          );
        }
        // Dropdown under the bell.
        return Align(
          alignment: Alignment.topRight,
          child: Padding(
            padding: EdgeInsets.only(top: 76, right: gutter),
            // Short browser windows: keep the dropdown inside the viewport.
            child: SizedBox(width: 400, height: (MediaQuery.sizeOf(ctx).height - 76 - 16).clamp(240, 540).toDouble(), child: panel),
          ),
        );
      },
      transitionBuilder: (ctx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return compact
            ? SlideTransition(position: Tween(begin: const Offset(1, 0), end: Offset.zero).animate(curved), child: child)
            : FadeTransition(
                opacity: curved,
                child: SlideTransition(position: Tween(begin: const Offset(0, -0.03), end: Offset.zero).animate(curved), child: child),
              );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final n = _center?.unread ?? 0;
    return IconButton(
      tooltip: n == 0 ? 'Notifications' : '$n unread notifications',
      onPressed: _openPanel,
      icon: Badge(
        isLabelVisible: n > 0,
        backgroundColor: MilkLinkColors.accent,
        label: Text(n > 99 ? '99+' : '$n'),
        child: Icon(n > 0 ? Icons.notifications : Icons.notifications_outlined, color: MilkLinkColors.heading),
      ),
    );
  }
}

/// The compact feed inside the dropdown or slide-over: latest notices, All/Unread, mark all read.
class _NotificationPanel extends StatefulWidget {
  const _NotificationPanel({required this.auth, required this.compact});
  final AuthController auth;
  final bool compact;

  @override
  State<_NotificationPanel> createState() => _NotificationPanelState();
}

class _NotificationPanelState extends State<_NotificationPanel> {
  bool _unreadOnly = false;
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _items = const [];

  NotificationCenter? get _center => widget.auth.notifications;

  @override
  void initState() {
    super.initState();
    _load();
    _center?.addListener(_load);
  }

  @override
  void dispose() {
    _center?.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.auth.api.get('/notifications', query: {'limit': '8', if (_unreadOnly) 'unreadOnly': 'true'});
      if (!mounted) return;
      setState(() {
        _items = asMaps(r.data);
        _error = null;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = errorText(e);
        _loading = false;
      });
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
      await _load();
      if (mounted) showMemberToast(context, title: 'All notifications marked as read', icon: Icons.done_all);
    } catch (e) {
      if (mounted) showMemberToast(context, title: errorText(e), icon: Icons.error_outline, color: MilkLinkColors.error);
    }
  }

  void _go(Map<String, dynamic> n) {
    final nav = Navigator.of(context);
    nav.pop();
    openNotification(nav.context, widget.auth, n);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unread = _center?.unread ?? _items.where((n) => n['readAt'] == null).length;
    final radius = widget.compact
        ? const BorderRadius.horizontal(left: Radius.circular(MilkLinkRadii.xl))
        : BorderRadius.circular(MilkLinkRadii.xl);
    return Material(
      color: Colors.white,
      elevation: 12,
      shadowColor: MilkLinkColors.shadow.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(borderRadius: radius),
      clipBehavior: Clip.antiAlias,
      child: SafeArea(
        left: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 8, 4),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Notifications', style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                  Text(unread == 0 ? 'You are all caught up' : '$unread unread', style: theme.textTheme.bodySmall),
                ]),
              ),
              if (unread > 0) TextButton(onPressed: _readAll, child: const Text('Mark all read')),
              IconButton(tooltip: 'Close', onPressed: () => Navigator.of(context).pop(), icon: const Icon(Icons.close)),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Wrap(spacing: 8, children: [
              ChoiceChip(label: const Text('All'), selected: !_unreadOnly, onSelected: (_) => _setUnread(false)),
              ChoiceChip(label: const Text('Unread'), selected: _unreadOnly, onSelected: (_) => _setUnread(true)),
            ]),
          ),
          const Divider(height: 16),
          Expanded(child: _body(theme)),
          const Divider(height: 1),
          TextButton(
            style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 16)),
            onPressed: () {
              Navigator.of(context).pop();
              milkLinkGo(context, Modules.notifications.path);
            },
            child: const Text('View all notifications'),
          ),
        ]),
      ),
    );
  }

  void _setUnread(bool v) {
    setState(() {
      _unreadOnly = v;
      _loading = true;
    });
    _load();
  }

  Widget _body(ThemeData theme) {
    if (_loading && _items.isEmpty) return const Center(child: CircularProgressIndicator());
    if (_error != null) return Padding(padding: const EdgeInsets.all(16), child: ErrorBanner(_error!));
    if (_items.isEmpty) {
      return EmptyState(_unreadOnly ? 'You have read every notification.' : 'No notifications yet.', icon: Icons.notifications_none);
    }
    return ListView.separated(
      itemCount: _items.length,
      separatorBuilder: (_, __) => const Divider(height: 1, indent: 68),
      itemBuilder: (_, i) {
        final n = _items[i];
        final isUnread = n['readAt'] == null;
        return InkWell(
          onTap: () => _go(n),
          child: Container(
            color: isUnread ? MilkLinkColors.paleBlue.withValues(alpha: 0.5) : null,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              CircleAvatar(
                radius: 18,
                backgroundColor: MilkLinkColors.primary.withValues(alpha: isUnread ? 0.15 : 0.06),
                child: Icon(notificationIcon('${n['type']}'), color: MilkLinkColors.primary, size: 18),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${n['title']}',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: isUnread ? FontWeight.w700 : FontWeight.w500)),
                  if ('${n['body'] ?? ''}'.isNotEmpty)
                    Text('${n['body']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
                  const SizedBox(height: 2),
                  Text(notificationAge(n['createdAt']), style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.primary)),
                ]),
              ),
              if (isUnread)
                Container(
                  width: 8,
                  height: 8,
                  margin: const EdgeInsets.only(top: 6, left: 8),
                  decoration: const BoxDecoration(color: MilkLinkColors.accent, shape: BoxShape.circle),
                ),
            ]),
          ),
        );
      },
    );
  }
}

/// Full-width strip under the header while unread notices wait. Dismissing it
/// hides it until more notices arrive. Not shown on the Notifications page.
class MemberNotificationBanner extends StatefulWidget {
  const MemberNotificationBanner({super.key, required this.auth, required this.location});
  final AuthController auth;
  final String location;

  @override
  State<MemberNotificationBanner> createState() => _MemberNotificationBannerState();
}

class _MemberNotificationBannerState extends State<MemberNotificationBanner> {
  /// Unread count when the user dismissed the banner; it returns once the count grows.
  int _dismissedAt = -1;

  NotificationCenter? get _center => widget.auth.notifications;

  @override
  void initState() {
    super.initState();
    _center?.addListener(_changed);
  }

  @override
  void dispose() {
    _center?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final n = _center?.unread ?? 0;
    final hidden = n == 0 || n <= _dismissedAt || widget.location.startsWith(Modules.notifications.path);
    return AnimatedSize(
      duration: const Duration(milliseconds: 200),
      child: hidden
          ? const SizedBox(width: double.infinity)
          : Container(
              width: double.infinity,
              color: MilkLinkColors.primary,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1440),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: memberGutter(context), vertical: 6),
                    child: Row(children: [
                      const Icon(Icons.notifications_active_outlined, color: Colors.white, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'You have $n unread notification${n == 1 ? '' : 's'} about your records.',
                          style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w500),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: Colors.white),
                        onPressed: () => milkLinkGo(context, Modules.notifications.path),
                        child: const Text('View', style: TextStyle(fontWeight: FontWeight.w700, decoration: TextDecoration.underline, decorationColor: Colors.white)),
                      ),
                      IconButton(
                        tooltip: 'Dismiss',
                        color: Colors.white,
                        iconSize: 18,
                        onPressed: () => setState(() => _dismissedAt = n),
                        icon: const Icon(Icons.close),
                      ),
                    ]),
                  ),
                ),
              ),
            ),
    );
  }
}
