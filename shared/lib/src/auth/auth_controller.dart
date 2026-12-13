import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import '../app/record_links.dart';
import '../offline/offline_queue.dart';
import '../realtime/notification_center.dart';
import 'app_user.dart';

enum AuthStatus { unknown, signedOut, activationRequired, signedIn }

class LegalVersions {
  LegalVersions(this.termsVersion, this.privacyVersion, this.emailConsentEn, this.emailConsentTl);
  final String termsVersion;
  final String privacyVersion;
  final String emailConsentEn;
  final String emailConsentTl;
}

/// Owns the session: login, activation, password change and logout.
/// The router listens to it to decide which screens are reachable.
class AuthController extends ChangeNotifier {
  AuthController(this.api) {
    api.onSessionExpired = _expire;
  }

  final ApiClient api;

  /// Live notifications and the offline queue, set by MilkLinkApp (null in tests).
  NotificationCenter? notifications;
  OfflineQueue? offline;

  AuthStatus _status = AuthStatus.unknown;
  AppUser? _user;
  String? _notice;

  AuthStatus get status => _status;
  AppUser? get user => _user;

  /// One-time message for the login screen (e.g. "session expired").
  String? takeNotice() {
    final n = _notice;
    _notice = null;
    return n;
  }

  Future<void> bootstrap() async {
    // URL handles for record pages (see RecordLinks), before any page is built.
    await RecordLinks.instance.load();
    if (await api.tokenStore.refreshToken() == null) {
      _set(null);
      return;
    }
    try {
      await refreshMe();
    } on ApiException catch (e) {
      if (!e.isNetwork) await api.tokenStore.clear();
      _set(null);
    }
  }

  Future<void> login(String username, String password) async {
    final result = await api.post('/auth/login', body: {'username': username.trim(), 'password': password}, auth: false);
    await _applySession(result.data as Map<String, dynamic>);
  }

  Future<void> refreshMe() async {
    final result = await api.get('/auth/me');
    _set(AppUser.fromJson(result.data as Map<String, dynamic>));
  }

  Future<LegalVersions> legalVersions() async {
    final d = (await api.get('/auth/legal', auth: false)).data as Map<String, dynamic>;
    final consent = (d['emailConsent'] as Map?) ?? const {};
    return LegalVersions(
      d['termsVersion'].toString(),
      d['privacyVersion'].toString(),
      consent['en']?.toString() ?? '',
      consent['tl']?.toString() ?? '',
    );
  }

  Future<void> acceptLegal(LegalVersions versions, {required bool emailConsent}) async {
    final result = await api.post('/auth/accept-legal', body: {
      'termsAccepted': true,
      'privacyAccepted': true,
      'termsVersion': versions.termsVersion,
      'privacyVersion': versions.privacyVersion,
      'emailConsent': emailConsent,
    });
    _set(AppUser.fromJson(result.data as Map<String, dynamic>));
  }

  /// Changing the password ends all other sessions and returns a new one.
  Future<void> changePassword(String currentPassword, String newPassword) async {
    final result = await api.post('/auth/change-password', body: {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    });
    await _applySession(result.data as Map<String, dynamic>);
  }

  /// Run while the session is still valid, before signing out
  /// (e.g. removing this device's push token). Failures are ignored.
  final List<Future<void> Function()> beforeLogout = [];

  Future<void> logout({bool allDevices = false}) async {
    for (final hook in beforeLogout) {
      try {
        await hook();
      } catch (_) {
        // Never block sign-out.
      }
    }
    try {
      final refreshToken = await api.tokenStore.refreshToken();
      await api.post('/auth/logout', body: {
        if (refreshToken != null) 'refreshToken': refreshToken,
        'allDevices': allDevices,
      });
    } catch (_) {
      // Local sign-out must succeed even if the server is unreachable.
    } finally {
      await api.tokenStore.clear();
      _set(null);
    }
  }

  /// Replaces the cached user after a profile change.
  void updateUser(Map<String, dynamic> json) => _set(AppUser.fromJson(json));

  Future<void> _applySession(Map<String, dynamic> data) async {
    await api.tokenStore.save(data['accessToken'] as String, data['refreshToken'] as String);
    _set(AppUser.fromJson(data['user'] as Map<String, dynamic>));
  }

  void _expire() {
    if (_user == null) return;
    _notice = 'Your session expired. Please log in again.';
    _set(null);
  }

  void _set(AppUser? user) {
    // Record-page handles belong to one signed-in account only.
    if (user == null || (_user != null && _user!.id != user.id)) RecordLinks.instance.clear();
    _user = user;
    _status = user == null
        ? AuthStatus.signedOut
        : (user.activationRequired ? AuthStatus.activationRequired : AuthStatus.signedIn);
    notifyListeners();
  }
}
