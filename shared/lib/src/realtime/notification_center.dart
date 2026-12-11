import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:socket_io_client/socket_io_client.dart' as io;

import '../api/api_client.dart';
import '../auth/app_user.dart';

/// Unread count and live notifications for the signed-in user.
/// Socket.IO delivers new notices instantly; a 60-second poll keeps the count
/// right if the socket cannot connect (e.g. behind a strict proxy).
class NotificationCenter extends ChangeNotifier {
  NotificationCenter(this.api, {this.useSocket = true});

  final ApiClient api;
  final bool useSocket;

  int _unread = 0;
  int get unread => _unread;

  /// The latest notice received live, for a snackbar. Cleared after reading.
  Map<String, dynamic>? _latest;
  Map<String, dynamic>? takeLatest() {
    final l = _latest;
    _latest = null;
    return l;
  }

  io.Socket? _socket;
  Timer? _poll;
  Timer? _reconnect;
  bool _active = false;

  /// Origin of the API, e.g. http://10.0.2.2:5000 for http://10.0.2.2:5000/api/v1.
  static String socketOrigin(String apiBaseUrl) => Uri.parse(apiBaseUrl).origin;

  Future<void> start() async {
    if (_active) return;
    _active = true;
    await refreshCount();
    _poll = Timer.periodic(const Duration(seconds: 60), (_) => refreshCount());
    if (useSocket) await _connect();
  }

  void stop() {
    _active = false;
    _poll?.cancel();
    _reconnect?.cancel();
    final old = _socket;
    _socket = null;
    old?.dispose();
    _unread = 0;
    _latest = null;
    notifyListeners();
  }

  @override
  void dispose() {
    stop();
    super.dispose();
  }

  Future<void> refreshCount() async {
    try {
      // This call also refreshes an expired access token before the socket reconnects.
      final r = await api.get('/notifications', query: {'limit': '1', 'unreadOnly': 'true'});
      _set((r.meta?['unread'] as num?)?.toInt() ?? 0);
    } catch (_) {
      // Offline: keep the last known count.
    }
  }

  void _set(int n) {
    if (n == _unread) return;
    _unread = n;
    notifyListeners();
  }

  Future<void> _connect() async {
    final old = _socket;
    _socket = null; // handlers of the old socket check this and stay quiet
    old?.dispose();
    final token = await api.tokenStore.accessToken();
    if (!_active || token == null) return;
    final s = io.io(
      socketOrigin(api.baseUrl),
      io.OptionBuilder().setTransports(['websocket']).setAuth({'token': token}).disableAutoConnect().disableReconnection().build(),
    );
    s.on('notification:new', (data) {
      if (data is Map) {
        _latest = Map<String, dynamic>.from(data);
        _unread += 1;
        notifyListeners();
      }
    });
    s.on('notification:count', (data) {
      if (data is Map && data['unread'] is num) _set((data['unread'] as num).toInt());
    });
    // The server closes the socket when the access token expires. Reconnect
    // with a fresh token after a short pause; our own reconnect avoids reusing a stale token.
    s.onDisconnect((_) {
      if (identical(s, _socket)) _scheduleReconnect();
    });
    s.onConnectError((_) {
      if (identical(s, _socket)) _scheduleReconnect();
    });
    _socket = s;
    s.connect();
  }

  void _scheduleReconnect() {
    if (!_active || (_reconnect?.isActive ?? false)) return;
    _reconnect = Timer(const Duration(seconds: 5), () async {
      await refreshCount();
      await _connect();
    });
  }

  Future<void> markRead(String id) async {
    await api.patch('/notifications/$id/read');
    await refreshCount();
  }

  Future<void> markAllRead() async {
    await api.patch('/notifications/read-all');
    _set(0);
  }
}

/// Where a notification link opens in the app. Null when there is no page.
/// Donor/recipient pages are chosen from the user's linked profiles, not the role name.
String? notificationRoute(Map<String, dynamic> n, {required AppUser? user}) {
  final donor = user?.isDonor ?? false;
  final recipient = user?.isRecipient ?? false;
  final link = n['link'] is Map ? n['link'] as Map : const {};
  final type = link['entityType'];
  final id = link['entityId'];
  switch (type) {
    case 'Schedule':
      return donor ? '/app/my-schedule' : '/app/schedules';
    case 'Donation':
      if (donor) return id == null ? '/app/my-donations/history' : '/app/my-donations/history?id=$id';
      return id == null ? '/app/donations' : '/app/donations/$id';
    case 'Request':
      return id == null ? null : '/app/requests/$id';
    case 'MilkBatch':
      return id == null ? '/app/batches' : '/app/batches/$id';
    // Donors and recipients have one page per content type; staff use News and Events.
    case 'Announcement':
      if (donor || recipient) return id == null ? '/app/announcements' : '/app/announcements?id=$id';
      return '/app/news';
    case 'Article':
      if (donor || recipient) return id == null ? '/app/articles' : '/app/articles?id=$id';
      return '/app/news?type=articles';
    case 'Event':
      if (donor || recipient) return id == null ? '/app/events' : '/app/events?id=$id';
      return '/app/news?type=events';
    case 'DonorApplication':
    case 'RecipientApplication':
      return donor || recipient ? '/app/my-application' : null;
    default:
      if ('${n['type']}'.startsWith('inventory.')) return '/app/storage';
      return null;
  }
}

/// Optional push integration (FCM on Android). The mobile app supplies one;
/// the shared package stays free of Firebase.
abstract class PushIntegration {
  /// Called after sign-in: request permission, get the device token, register it.
  Future<void> attach(ApiClient api);

  /// Called before sign-out while the session is still valid: unregister the token.
  Future<void> detach(ApiClient api);
}
