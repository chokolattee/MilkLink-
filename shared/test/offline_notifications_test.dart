import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milklink_shared/milklink_shared.dart';

ApiClient clientWith(Future<http.Response> Function(http.Request req) handler) =>
    ApiClient(baseUrl: 'http://x/api/v1', tokenStore: MemoryTokenStore(), httpClient: MockClient(handler));

http.Response ok(Object data, [int status = 201]) => http.Response(jsonEncode({'success': true, 'data': data}), status);
http.Response fail(int status, String code) =>
    http.Response(jsonEncode({'success': false, 'error': {'code': code, 'message': code}}), status);

void main() {
  group('failure classification', () {
    test('network, server and rate-limit errors are retried later', () {
      expect(classifyFailure(ApiException(0, 'NETWORK_ERROR', 'x')), SyncStatus.pendingSync);
      expect(classifyFailure(ApiException(503, 'INTERNAL_ERROR', 'x')), SyncStatus.pendingSync);
      expect(classifyFailure(ApiException(429, 'RATE_LIMITED', 'x')), SyncStatus.pendingSync);
    });
    test('a conflict needs a person to review it', () {
      expect(classifyFailure(ApiException(409, 'CONFLICT', 'x')), SyncStatus.requiresReview);
    });
    test('validation and permission errors fail without retry', () {
      expect(classifyFailure(ApiException(400, 'VALIDATION_ERROR', 'x')), SyncStatus.syncFailed);
      expect(classifyFailure(ApiException(403, 'FORBIDDEN', 'x')), SyncStatus.syncFailed);
    });
    test('backoff doubles and is capped at 15 minutes', () {
      expect(backoffDelay(1), const Duration(seconds: 10));
      expect(backoffDelay(2), const Duration(seconds: 20));
      expect(backoffDelay(3), const Duration(seconds: 40));
      expect(backoffDelay(30), const Duration(minutes: 15));
    });
  });

  group('offline queue', () {
    test('sends each item with its id as the Idempotency-Key', () async {
      final keys = <String?>[];
      final q = OfflineQueue(clientWith((req) async {
        keys.add(req.headers['Idempotency-Key']);
        return ok({'_id': 'd1'});
      }), storage: MemoryQueueStorage());
      await q.attach('u1');
      await q.enqueue(id: 'key-1', label: 'Collection', path: '/donations', body: {'a': 1});
      await q.syncNow();
      expect(keys, contains('key-1'));
      expect(q.items.single.status, SyncStatus.synced);
      expect(q.pendingCount, 0);
      q.detach();
    });

    test('enqueue with the same id does not duplicate', () async {
      final q = OfflineQueue(clientWith((_) async => throw Exception('offline')), storage: MemoryQueueStorage());
      await q.attach('u1');
      await q.enqueue(id: 'k', label: 'A', path: '/schedules', body: {});
      await q.enqueue(id: 'k', label: 'A', path: '/schedules', body: {});
      expect(q.items.length, 1);
      q.detach();
    });

    test('a network failure keeps the item waiting with a backoff', () async {
      final now = DateTime(2026, 1, 1, 8);
      final q = OfflineQueue(clientWith((_) async => throw Exception('offline')), storage: MemoryQueueStorage(), clock: () => now);
      await q.attach('u1');
      await q.enqueue(id: 'k', label: 'A', path: '/donations', body: {});
      await q.syncNow();
      final i = q.items.single;
      expect(i.status, SyncStatus.pendingSync);
      expect(i.attempts, greaterThanOrEqualTo(1));
      expect(i.nextAttemptAt!.isAfter(now), isTrue);
      q.detach();
    });

    test('a 409 is marked for review and not retried automatically', () async {
      var calls = 0;
      final q = OfflineQueue(clientWith((_) async {
        calls++;
        return fail(409, 'CONFLICT');
      }), storage: MemoryQueueStorage());
      await q.attach('u1');
      await q.enqueue(id: 'k', label: 'A', path: '/donations', body: {});
      await q.syncNow();
      final after = calls;
      await q.syncNow();
      expect(q.items.single.status, SyncStatus.requiresReview);
      expect(calls, after);
      q.detach();
    });

    test('queues are kept per user', () async {
      final storage = MemoryQueueStorage();
      final q = OfflineQueue(clientWith((_) async => throw Exception('offline')), storage: storage);
      await q.attach('u1');
      await q.enqueue(id: 'k', label: 'A', path: '/donations', body: {});
      q.detach();
      await q.attach('u2');
      expect(q.items, isEmpty);
      q.detach();
      await q.attach('u1');
      expect(q.items.length, 1);
      q.detach();
    });

    test('discard removes the item', () async {
      final q = OfflineQueue(clientWith((_) async => throw Exception('offline')), storage: MemoryQueueStorage());
      await q.attach('u1');
      await q.enqueue(id: 'k', label: 'A', path: '/donations', body: {});
      await q.discard('k');
      expect(q.items, isEmpty);
      q.detach();
    });
  });

  group('notifications', () {
    Map<String, dynamic> n(String type, [String? id, String kind = '']) => {
          'type': kind,
          'link': {'entityType': type, if (id != null) 'entityId': id},
        };

    AppUser account(String role, {String? donor, String? recipient}) => AppUser.fromJson({
          '_id': 'u1', 'fullName': 'A', 'username': 'a', 'role': role, 'accountStatus': 'Active',
          'permissions': <String>[], if (donor != null) 'donor': donor, if (recipient != null) 'recipient': recipient,
        });

    test('links open the matching page for the account', () {
      final staff = account('Staff');
      final donor = account('User', donor: 'd1');
      final recipient = account('User', recipient: 'r1');
      expect(notificationRoute(n('Donation', 'd1'), user: staff), '/app/donations/d1');
      expect(notificationRoute(n('Donation', 'd1'), user: donor), '/app/my-donations/history?id=d1');
      expect(notificationRoute(n('Schedule'), user: donor), '/app/my-schedule');
      expect(notificationRoute(n('Schedule'), user: staff), '/app/schedules');
      expect(notificationRoute(n('Request', 'r1'), user: recipient), '/app/requests/r1');
      expect(notificationRoute(n('MilkBatch', 'b1'), user: staff), '/app/batches/b1');
      expect(notificationRoute(n('Announcement'), user: donor), '/app/announcements');
      expect(notificationRoute(n('Announcement', 'a1'), user: recipient), '/app/announcements?id=a1');
      expect(notificationRoute(n('Article', 'x1'), user: donor), '/app/articles?id=x1');
      expect(notificationRoute(n('Event', 'e1'), user: recipient), '/app/events?id=e1');
      expect(notificationRoute(n('Announcement'), user: staff), '/app/news');
      expect(notificationRoute(n('Unknown'), user: staff), isNull);
      expect(notificationRoute({'type': 'inventory.expiring'}, user: staff), '/app/storage');
    });

    test('donor and recipient pages come from linked profiles, not role names', () {
      expect(account('User', donor: 'd1').isDonor, isTrue);
      expect(account('User', recipient: 'r1').isRecipient, isTrue);
      final both = account('User', donor: 'd1', recipient: 'r1');
      expect(both.isDonor && both.isRecipient, isTrue);
      expect(account('User').isDonor, isFalse);
      expect(account('Donor').isDonor, isFalse);
      expect(account('Staff', donor: 'd1').isDonor, isFalse);
      expect(notificationRoute(n('DonorApplication'), user: account('User')), isNull);
    });

    test('the socket connects to the API origin', () {
      expect(NotificationCenter.socketOrigin('http://10.0.2.2:5000/api/v1'), 'http://10.0.2.2:5000');
    });

    test('notifications and sync pages are open to every signed-in user', () async {
      final user = {
        '_id': 'u1', 'fullName': 'A', 'username': 'a', 'role': 'User', 'donor': 'd1', 'accountStatus': 'Active',
        'permissions': <String>[], 'mustChangePassword': false, 'activationRequired': false,
        'emailNotifications': {'enabled': false},
      };
      final auth = AuthController(clientWith((_) async => ok({'accessToken': 'a', 'refreshToken': 'r', 'user': user}, 200)));
      await auth.login('a', 'pw');
      expect(authRedirect(auth, '/app/notifications'), isNull);
      expect(authRedirect(auth, '/app/sync'), isNull);
    });
  });
}
