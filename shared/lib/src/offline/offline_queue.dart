import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/api_client.dart';

/// Sync states from shared/contracts/statuses.json (syncStatuses).
enum SyncStatus { savedLocally, pendingSync, syncing, synced, syncFailed, requiresReview }

const syncStatusLabels = {
  SyncStatus.savedLocally: 'Saved on this device',
  SyncStatus.pendingSync: 'Waiting to sync',
  SyncStatus.syncing: 'Syncing',
  SyncStatus.synced: 'Synced',
  SyncStatus.syncFailed: 'Sync failed',
  SyncStatus.requiresReview: 'Needs review',
};

/// One API call recorded while offline. Its id is sent as the Idempotency-Key,
/// so a retry after a lost response never creates a second record.
class QueuedAction {
  QueuedAction({
    required this.id,
    required this.label,
    required this.path,
    required this.body,
    required this.createdAt,
    this.status = SyncStatus.savedLocally,
    this.attempts = 0,
    this.lastError,
    this.nextAttemptAt,
    this.result,
  });

  final String id;
  final String label;
  final String path;
  final Map<String, dynamic> body;
  final DateTime createdAt;
  SyncStatus status;
  int attempts;
  String? lastError;
  DateTime? nextAttemptAt;
  Map<String, dynamic>? result;

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'path': path,
        'body': body,
        'createdAt': createdAt.toIso8601String(),
        'status': status.name,
        'attempts': attempts,
        'lastError': lastError,
        'nextAttemptAt': nextAttemptAt?.toIso8601String(),
        'result': result,
      };

  factory QueuedAction.fromJson(Map<String, dynamic> j) => QueuedAction(
        id: j['id'] as String,
        label: j['label'] as String? ?? '',
        path: j['path'] as String,
        body: Map<String, dynamic>.from(j['body'] as Map),
        createdAt: DateTime.parse(j['createdAt'] as String),
        status: _restoredStatus(j['status']),
        attempts: j['attempts'] as int? ?? 0,
        lastError: j['lastError'] as String?,
        nextAttemptAt: j['nextAttemptAt'] == null ? null : DateTime.parse(j['nextAttemptAt'] as String),
        result: j['result'] == null ? null : Map<String, dynamic>.from(j['result'] as Map),
      );
}

/// An item caught mid-sync when the app closed is simply retried.
SyncStatus _restoredStatus(dynamic raw) {
  final s = SyncStatus.values.firstWhere((s) => s.name == raw, orElse: () => SyncStatus.pendingSync);
  return s == SyncStatus.syncing ? SyncStatus.pendingSync : s;
}

/// What to do after a failed attempt.
SyncStatus classifyFailure(Object error) {
  if (error is ApiException) {
    if (error.isNetwork || error.status >= 500 || error.status == 429 || error.status == 401) return SyncStatus.pendingSync;
    if (error.status == 409) return SyncStatus.requiresReview; // the server state changed: a person must decide
    return SyncStatus.syncFailed; // validation or permission problem: retrying will not help
  }
  return SyncStatus.pendingSync;
}

/// Exponential backoff: 10 s, 20 s, 40 s ... capped at 15 minutes.
Duration backoffDelay(int attempts) {
  final seconds = 10 * pow(2, max(0, attempts - 1));
  return Duration(seconds: min(seconds.toInt(), 15 * 60));
}

/// Where the queue is persisted. Encrypted on Android (Keystore).
abstract class QueueStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class SecureQueueStorage implements QueueStorage {
  SecureQueueStorage([FlutterSecureStorage? storage]) : _s = storage ?? const FlutterSecureStorage();
  final FlutterSecureStorage _s;
  @override
  Future<String?> read(String key) => _s.read(key: key);
  @override
  Future<void> write(String key, String value) => _s.write(key: key, value: value);
}

class MemoryQueueStorage implements QueueStorage {
  final Map<String, String> data = {};
  @override
  Future<String?> read(String key) async => data[key];
  @override
  Future<void> write(String key, String value) async => data[key] = value;
}

/// Offline queue for one signed-in user. Items of another user on a shared
/// device are never sent with this user's session.
class OfflineQueue extends ChangeNotifier {
  OfflineQueue(this.api, {QueueStorage? storage, DateTime Function()? clock})
      : _storage = storage ?? SecureQueueStorage(),
        _now = clock ?? DateTime.now;

  final ApiClient api;
  final QueueStorage _storage;
  final DateTime Function() _now;
  String? _userId;
  List<QueuedAction> _items = [];
  bool _busy = false;
  Timer? _timer;

  List<QueuedAction> get items => List.unmodifiable(_items);
  int get pendingCount => _items.where((i) => i.status != SyncStatus.synced).length;
  bool get busy => _busy;

  String get _key => 'milklink.offline.$_userId';

  Future<void> attach(String userId) async {
    _userId = userId;
    final raw = await _storage.read(_key);
    _items = raw == null ? [] : (jsonDecode(raw) as List).map((e) => QueuedAction.fromJson(Map<String, dynamic>.from(e as Map))).toList();
    _prune();
    notifyListeners();
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 30), (_) => syncNow());
    unawaited(syncNow());
  }

  void detach() {
    _timer?.cancel();
    _timer = null;
    _userId = null;
    _items = [];
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _save() async {
    if (_userId == null) return;
    await _storage.write(_key, jsonEncode(_items.map((i) => i.toJson()).toList()));
  }

  /// Synced items are kept for 24 hours so staff can see what went through.
  void _prune() {
    final cutoff = _now().subtract(const Duration(hours: 24));
    _items.removeWhere((i) => i.status == SyncStatus.synced && i.createdAt.isBefore(cutoff));
  }

  /// Saves a POST for later. [id] is reused as the Idempotency-Key, so pass the
  /// key of the online attempt that failed.
  Future<QueuedAction> enqueue({required String id, required String label, required String path, required Map<String, dynamic> body}) async {
    if (_userId == null) throw StateError('Sign in first');
    final existing = _items.where((i) => i.id == id);
    if (existing.isNotEmpty) return existing.first;
    final item = QueuedAction(id: id, label: label, path: path, body: body, createdAt: _now());
    _items.add(item);
    await _save();
    notifyListeners();
    return item;
  }

  /// Sends due items in order. A network failure stops the run (still offline);
  /// other failures are recorded per item.
  Future<void> syncNow({bool force = false}) async {
    if (_busy || _userId == null) return;
    _busy = true;
    notifyListeners();
    try {
      for (final item in List.of(_items)) {
        final due = item.status == SyncStatus.savedLocally ||
            (item.status == SyncStatus.pendingSync && (force || item.nextAttemptAt == null || !item.nextAttemptAt!.isAfter(_now())));
        if (!due) continue;
        item.status = SyncStatus.syncing;
        notifyListeners();
        try {
          final r = await api.post(item.path, body: item.body, headers: {'Idempotency-Key': item.id});
          item.status = SyncStatus.synced;
          item.lastError = null;
          item.result = r.data is Map ? Map<String, dynamic>.from(r.data as Map) : null;
        } catch (e) {
          item.attempts += 1;
          item.status = classifyFailure(e);
          item.lastError = e is ApiException ? e.message : '$e';
          if (item.status == SyncStatus.pendingSync) item.nextAttemptAt = _now().add(backoffDelay(item.attempts));
          await _save();
          if (e is ApiException && (e.isNetwork || e.status == 401)) break;
        }
        await _save();
      }
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Sends a failed or review item again (e.g. after fixing the cause on the server).
  Future<void> retry(String id) async {
    for (final i in _items.where((i) => i.id == id)) {
      i.status = SyncStatus.pendingSync;
      i.nextAttemptAt = null;
    }
    await _save();
    await syncNow(force: true);
  }

  Future<void> discard(String id) async {
    _items.removeWhere((i) => i.id == id);
    await _save();
    notifyListeners();
  }
}
