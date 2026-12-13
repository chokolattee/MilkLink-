import 'dart:convert';
import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Keeps database ids out of page URLs, browser history and copied links.
///
/// Record pages are addressed as `/app/donors/<handle>` instead of
/// `/app/donors/<ObjectId>`. A handle is 128 random bits (base64url, 22
/// characters) minted on this device when a page is opened; it is not derived
/// from the id, so it reveals nothing and cannot be guessed or enumerated.
/// The handle-to-id map belongs to the signed-in session: it is kept in
/// secure storage so a browser refresh still works, and erased on sign-out.
/// A copied link therefore opens nothing for anyone else, or after sign-out.
///
/// This hides identifiers only. Access to every record is still decided by
/// the API (authentication, role, permissions and record ownership).
class RecordLinks {
  RecordLinks._();
  static final RecordLinks instance = RecordLinks._();

  static const _storageKey = 'milklink.recordLinks';
  // Oldest handles are dropped past this many, so the map stays small.
  static const _maxEntries = 300;

  static final RegExp objectId = RegExp(r'^[0-9a-fA-F]{24}$');
  static final RegExp handleFormat = RegExp(r'^[A-Za-z0-9_-]{22}$');

  final FlutterSecureStorage _storage = const FlutterSecureStorage();
  final Random _random = Random.secure();
  // Insertion-ordered: handle -> id.
  final Map<String, String> _byHandle = {};
  final Map<String, String> _byId = {};

  /// Restores this session's handles (call once at start-up).
  Future<void> load() async {
    try {
      final raw = await _storage.read(key: _storageKey);
      if (raw == null) return;
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return;
      decoded.forEach((h, id) {
        if (h is String && id is String && handleFormat.hasMatch(h) && objectId.hasMatch(id)) _put(h, id);
      });
    } catch (_) {
      // Unreadable storage: start empty; old links fall back to their list page.
    }
  }

  /// Forgets every handle (sign-out, session expiry, another account).
  Future<void> clear() async {
    _byHandle.clear();
    _byId.clear();
    try {
      await _storage.delete(key: _storageKey);
    } catch (_) {}
  }

  /// The handle for [id], minting one the first time.
  String handleFor(String id) {
    final existing = _byId[id];
    if (existing != null) return existing;
    final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
    final handle = base64Url.encode(bytes).replaceAll('=', '');
    _put(handle, id);
    _persist();
    return handle;
  }

  /// The id behind [handle], or null when this session never issued it.
  String? idFor(String handle) => _byHandle[handle];

  bool isHandle(String value) => _byHandle.containsKey(value);

  void _put(String handle, String id) {
    _byHandle[handle] = id;
    _byId[id] = handle;
    while (_byHandle.length > _maxEntries) {
      final oldest = _byHandle.keys.first;
      _byId.remove(_byHandle.remove(oldest));
    }
  }

  void _persist() {
    _storage.write(key: _storageKey, value: jsonEncode(_byHandle)).catchError((_) {});
  }
}
