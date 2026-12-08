import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../auth/auth_controller.dart';
import '../offline/offline_queue.dart';
import '../realtime/notification_center.dart';

/// App-bar bell with the unread count. Shows a snackbar when a notice arrives live.
class NotificationBell extends StatefulWidget {
  const NotificationBell({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NotificationBell> createState() => _NotificationBellState();
}

class _NotificationBellState extends State<NotificationBell> {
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
      final route = notificationRoute(latest, role: widget.auth.user?.role ?? '');
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
        content: Text('${latest['title']}'),
        action: route == null ? null : SnackBarAction(label: 'Open', onPressed: () => context.go(route)),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _center?.unread ?? 0;
    return IconButton(
      tooltip: n == 0 ? 'Notifications' : '$n unread notifications',
      onPressed: () => context.go('/app/notifications'),
      icon: Badge(isLabelVisible: n > 0, label: Text(n > 99 ? '99+' : '$n'), child: const Icon(Icons.notifications_outlined)),
    );
  }
}

/// App-bar indicator shown only while offline items are waiting.
class SyncIndicator extends StatefulWidget {
  const SyncIndicator({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SyncIndicator> createState() => _SyncIndicatorState();
}

class _SyncIndicatorState extends State<SyncIndicator> {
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

  @override
  Widget build(BuildContext context) {
    final q = _q;
    if (q == null || q.pendingCount == 0) return const SizedBox.shrink();
    final attention = q.items.any((i) => i.status == SyncStatus.syncFailed || i.status == SyncStatus.requiresReview);
    return IconButton(
      tooltip: '${q.pendingCount} item(s) not yet synced',
      onPressed: () => context.go('/app/sync'),
      icon: Badge(
        label: Text('${q.pendingCount}'),
        backgroundColor: attention ? Colors.red : null,
        child: Icon(q.busy ? Icons.sync : Icons.cloud_off_outlined),
      ),
    );
  }
}
