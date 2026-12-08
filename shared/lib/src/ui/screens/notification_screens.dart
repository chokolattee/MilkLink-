import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../auth/auth_controller.dart';
import '../../offline/offline_queue.dart';
import '../../realtime/notification_center.dart';
import '../widgets.dart';
import 'operations_common.dart';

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

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  List<Map<String, dynamic>> _items = [];
  bool _unreadOnly = false;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final r = await widget.auth.api.get('/notifications', query: {'limit': '100', if (_unreadOnly) 'unreadOnly': 'true'});
      setState(() => _items = asMaps(r.data));
    } catch (e) {
      setState(() => _error = errorText(e));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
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
    final route = notificationRoute(n, role: widget.auth.user!.role);
    if (route != null) {
      context.go(route);
    } else {
      await _load();
    }
  }

  Future<void> _readAll() async {
    try {
      final center = widget.auth.notifications;
      if (center != null) {
        await center.markAllRead();
      } else {
        await widget.auth.api.patch('/notifications/read-all');
      }
      await _load();
    } catch (e) {
      if (mounted) showSnack(context, errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [
          Expanded(child: Text('Notifications', style: Theme.of(context).textTheme.headlineMedium)),
          TextButton(onPressed: _readAll, child: const Text('Mark all read')),
        ]),
        FilterChip(
          label: const Text('Unread only'),
          selected: _unreadOnly,
          onSelected: (v) {
            _unreadOnly = v;
            _load();
          },
        ),
        const SizedBox(height: 8),
        if (_loading) const LinearProgressIndicator(),
        if (_error != null) ErrorBanner(_error!),
        if (!_loading && _items.isEmpty) const EmptyState('No notifications.', icon: Icons.notifications_none),
        ..._items.map((n) {
          final unread = n['readAt'] == null;
          return Card(
            child: ListTile(
              leading: Icon(unread ? Icons.circle : Icons.circle_outlined, size: 12, color: unread ? Theme.of(context).colorScheme.primary : null),
              title: Text('${n['title']}', style: TextStyle(fontWeight: unread ? FontWeight.w700 : FontWeight.normal)),
              subtitle: Text('${n['body'] ?? ''}\n${formatDateTime(parseDate(n['createdAt']))}'),
              isThreeLine: true,
              onTap: () => _open(n),
            ),
          );
        }),
      ]),
    );
  }
}

/// Items recorded offline on this device and their sync state.
class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, required this.auth});
  final AuthController auth;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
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
    final ok = await confirmDialog(context,
        title: 'Discard this item?',
        message: '"${i.label}" will be removed from this device and will not be sent. This cannot be undone.',
        confirm: 'Discard');
    if (ok) await _q!.discard(i.id);
  }

  @override
  Widget build(BuildContext context) {
    final q = _q;
    if (q == null) return const Center(child: Text('Offline sync is not available.'));
    final items = q.items.reversed.toList();
    return ListView(padding: const EdgeInsets.all(16), children: [
      Row(children: [
        Expanded(child: Text('Offline sync', style: Theme.of(context).textTheme.headlineMedium)),
        ElevatedButton.icon(
          onPressed: q.busy ? null : () => q.syncNow(force: true),
          icon: const Icon(Icons.sync),
          label: Text(q.busy ? 'Syncing…' : 'Sync now'),
        ),
      ]),
      const InfoBanner('Records saved while offline are sent automatically when the connection returns. '
          'Each one is sent with its own key, so it is never recorded twice.'),
      if (items.isEmpty) const EmptyState('Nothing waiting on this device.', icon: Icons.cloud_done_outlined),
      ...items.map((i) => Card(
            child: ListTile(
              title: Text(i.label),
              subtitle: Text([
                'Saved ${formatDateTime(i.createdAt.toLocal())}',
                if (i.attempts > 0) '${i.attempts} attempt(s)',
                if (i.status == SyncStatus.pendingSync && i.nextAttemptAt != null) 'next try ${formatDateTime(i.nextAttemptAt!.toLocal())}',
                if (i.lastError != null && i.status != SyncStatus.synced) i.lastError!,
                if (i.status == SyncStatus.requiresReview) 'The server data changed since this was recorded. Check the record online, then retry or discard.',
              ].join('\n')),
              isThreeLine: true,
              trailing: Wrap(spacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                StatusBadge(syncStatusLabels[i.status]!),
                if (i.status == SyncStatus.syncFailed || i.status == SyncStatus.requiresReview)
                  IconButton(tooltip: 'Retry', icon: const Icon(Icons.refresh), onPressed: () => q.retry(i.id)),
                if (i.status != SyncStatus.syncing && i.status != SyncStatus.synced)
                  IconButton(tooltip: 'Discard', icon: const Icon(Icons.delete_outline), onPressed: () => _discard(i)),
              ]),
            ),
          )),
    ]);
  }
}
