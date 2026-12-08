import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// FCM push for Android. Push is optional: if Firebase is not configured
/// (no google-services.json), every call quietly does nothing and the app
/// still gets notifications in-app through Socket.IO and polling.
class FcmPush implements PushIntegration {
  bool? _ready;
  String? _token;
  StreamSubscription<String>? _refresh;

  Future<bool> _init() async {
    if (_ready != null) return _ready!;
    try {
      await Firebase.initializeApp();
      _ready = true;
    } catch (_) {
      _ready = false;
    }
    return _ready!;
  }

  @override
  Future<void> attach(ApiClient api) async {
    if (!await _init()) return;
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (settings.authorizationStatus == AuthorizationStatus.denied) return;
    final token = await messaging.getToken();
    if (token != null) await _register(api, token);
    await _refresh?.cancel();
    _refresh = messaging.onTokenRefresh.listen((t) => _register(api, t).catchError((Object _) {}));
  }

  Future<void> _register(ApiClient api, String token) async {
    _token = token;
    await api.post('/notifications/devices', body: {'token': token, 'platform': 'android'});
  }

  @override
  Future<void> detach(ApiClient api) async {
    await _refresh?.cancel();
    _refresh = null;
    final token = _token;
    _token = null;
    if (token != null) await api.post('/notifications/devices/remove', body: {'token': token});
  }
}
