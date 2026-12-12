import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/app/web_pages.dart';
import 'package:milklink_website/components/local_query.dart';
import 'package:milklink_website/components/paged_query.dart';
import 'package:milklink_website/features/admin/user_pages.dart';
import 'package:milklink_website/navigation/web_nav.dart';

Map<String, dynamic> userJson(String role, [List<String> permissions = const []]) => {
      '_id': 'u1',
      'fullName': 'Ana Santos',
      'username': 'asantos1234',
      // Shorthand: 'Donor'/'Recipient' means a User account with that linked profile.
      'role': role == 'Donor' || role == 'Recipient' ? 'User' : role,
      if (role == 'Donor') 'donor': 'd1',
      if (role == 'Recipient') 'recipient': 'r1',
      'accountStatus': 'Active',
      'permissions': permissions,
      'mustChangePassword': false,
      'activationRequired': false,
      'emailNotifications': {'enabled': false},
    };

AppUser user(String role, [List<String> permissions = const []]) => AppUser.fromJson(userJson(role, permissions));

Iterable<String> keys(List<NavGroup> g) => g.expand((e) => e.modules).map((m) => m.key);

void main() {
  group('UI-3 sidebar', () {
    test('donor portal has the screening, schedule and history pages', () {
      expect(keys(webNav(user('Donor'))), containsAll(['my-application', 'screening', 'my-schedule', 'my-donations', 'donation-history']));
    });

    test('recipient portal has child, assessment and request pages', () {
      expect(keys(webNav(user('Recipient'))), containsAll(['child', 'assessment', 'request-milk', 'my-requests', 'my-request-history']));
    });

    test('general staff get recipient management but no specialized modules', () {
      final k = keys(webNav(user('Staff', ['recipients.manage', 'requests.manage'])));
      expect(k, containsAll(['recipients', 'recipient-applications', 'requests', 'request-history']));
      expect(k, isNot(contains('laboratory')));
      expect(k, isNot(contains('transfers')));
      expect(k, isNot(contains('dispensing')));
      expect(k, isNot(contains('staff')));
    });

    test('specialized staff see only their own modules', () {
      expect(keys(webNav(user('Staff', ['laboratory.manage']))), containsAll(['laboratory']));
      expect(keys(webNav(user('Staff', ['laboratory.manage']))), isNot(contains('pasteurization')));
      expect(keys(webNav(user('Staff', ['delivery.manage']))), containsAll(['dispensing', 'deliveries']));
      // Storage staff get Inventory and Storage only: transfers, quarantine and disposal pages are gone.
      expect(keys(webNav(user('Staff', ['storage.manage']))), contains('storage'));
      expect(keys(webNav(user('Staff', ['storage.manage']))), isNot(contains('transfers')));
    });

    test('admin gets staff, outposts and audit logs', () {
      expect(keys(webNav(user('Admin'))), containsAll(['users', 'outposts', 'audit-logs', 'site-settings', 'donors', 'recipients']));
      // Filtered or read-only duplicates of other admin pages are not listed for admins.
      expect(keys(webNav(user('Admin'))), isNot(anyOf(contains('staff'), contains('storage-units'), contains('laboratory'), contains('pasteurization'), contains('news'), contains('transfers'))));
      expect(keys(webNav(user('Admin'))), isNot(contains('deliveries'))); // personal courier list is for delivery staff
    });

    test('every sidebar module has its own website page (UI-3b: no shared screens left)', () {
      // Application lists are served by the '/app/applications/:kind' pattern.
      bool covered(String path) => webPages.containsKey(path) || path.startsWith('/app/applications/');
      for (final u in [
        user('Donor'),
        user('Recipient'),
        user('Admin'),
        user('SuperAdmin'),
        user('Staff', ['delivery.manage', 'storage.manage', 'laboratory.manage', 'collection.manage', 'pasteurization.manage', 'donors.manage']),
      ]) {
        for (final m in webNav(u).expand((g) => g.modules)) {
          expect(covered(m.path), isTrue, reason: '${m.path} has no website page');
        }
      }
    });

    test('detail and form paths of rebuilt modules are website pages', () {
      expect(webPages.keys, containsAll(['/app/collections/new', '/app/donations/:id', '/app/batches/new', '/app/batches/:id']));
      // Fixed paths must come before the :id pattern (first match wins).
      final keys = webPages.keys.toList();
      expect(keys.indexOf('/app/batches/new'), lessThan(keys.indexOf('/app/batches/:id')));
    });

    test('website-only modules stay off the mobile app; UI-5a donor and recipient modules are on both', () {
      expect(Modules.forPlatform(ModulePlatform.mobile), isNot(contains(Modules.outposts)));
      expect(Modules.forPlatform(ModulePlatform.mobile), contains(Modules.requestMilk));
      expect(Modules.forPlatform(ModulePlatform.website), contains(Modules.requestMilk));
    });
  });

  group('route guard', () {
    AuthController signedIn(String role, [List<String> permissions = const []]) =>
        AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore()))..updateUser(userJson(role, permissions));

    test('catalogued pages follow their module rule', () {
      expect(authRedirect(signedIn('Donor'), '/app/outposts'), '/app/home');
      expect(authRedirect(signedIn('Staff', ['requests.manage']), '/app/audit-logs'), '/app/home');
      expect(authRedirect(signedIn('Admin'), '/app/audit-logs'), isNull);
      expect(authRedirect(signedIn('Recipient'), '/app/request-milk'), isNull);
      expect(authRedirect(signedIn('Donor'), '/app/request-milk'), '/app/home');
      expect(authRedirect(signedIn('Staff', ['requests.manage']), '/app/recipients/abc'), isNull);
      expect(authRedirect(signedIn('Staff', ['collection.manage']), '/app/recipients/abc'), '/app/home');
    });

    test('recipients may still open their own request detail', () {
      expect(authRedirect(signedIn('Recipient'), '/app/requests/abc'), isNull);
      expect(authRedirect(signedIn('Recipient'), '/app/requests'), '/app/home');
    });
  });

  group('PagedQuery fixed conditions', () {
    test('are always sent and survive "Clear filters"', () {
      final q = PagedQuery(
        api: ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore()),
        path: '/inventory',
        filters: {'unitType': 'Bag'},
        fixed: const {'pendingTransfer': 'true'},
      );
      expect(q.query['pendingTransfer'], 'true');
      expect(q.filters.containsKey('pendingTransfer'), isFalse);
      q.clearFilters();
      expect(q.query['pendingTransfer'], 'true');
      expect(q.query.containsKey('unitType'), isFalse);
      q.dispose();
    });
  });

  group('account rules', () {
    test('admins never change themselves, SuperAdmins, or (unless SuperAdmin) other admins', () {
      final admin = user('Admin');
      expect(canManageAccount(admin, {'_id': 'u1', 'role': 'Staff'}), isFalse); // self
      expect(canManageAccount(admin, {'_id': 'x', 'role': 'Staff'}), isTrue);
      expect(canManageAccount(admin, {'_id': 'x', 'role': 'Admin'}), isFalse);
      expect(canManageAccount(user('SuperAdmin'), {'_id': 'x', 'role': 'Admin'}), isTrue);
      expect(canManageAccount(user('SuperAdmin'), {'_id': 'x', 'role': 'SuperAdmin'}), isFalse);
    });
  });

  group('LocalQuery', () {
    final rows = [
      {'_id': '1', 'donationCode': 'DN-3', 'collectionDate': '2026-03-01', 'totalVolumeMl': 300, 'collectionStatus': 'Received'},
      {'_id': '2', 'donationCode': 'DN-1', 'collectionDate': '2026-01-01', 'totalVolumeMl': 100, 'collectionStatus': 'Recorded'},
      {'_id': '3', 'donationCode': 'DN-2', 'collectionDate': '2026-02-01', 'totalVolumeMl': 200, 'collectionStatus': 'Received'},
    ];
    late int calls;
    ApiClient api() {
      calls = 0;
      return ApiClient(
        baseUrl: 'http://x',
        tokenStore: MemoryTokenStore(),
        httpClient: MockClient((_) async {
          calls++;
          return http.Response(jsonEncode({'success': true, 'data': rows}), 200);
        }),
      );
    }

    test('sorts, filters, searches and pages in memory with one fetch', () async {
      final q = LocalQuery(api: api(), path: '/donations/mine', searchKeys: const ['donationCode'], sortKey: 'collectionDate', pageSize: 2);
      await q.load();
      expect(q.rows.map((r) => r['donationCode']), ['DN-3', 'DN-2']);
      expect(q.total, 3);

      q.setFilter('collectionStatus', 'Received');
      await Future<void>.delayed(Duration.zero);
      expect(q.total, 2);

      q.setSort('totalVolumeMl', true);
      await Future<void>.delayed(Duration.zero);
      expect(q.rows.first['donationCode'], 'DN-2');
      expect(calls, 1);

      await q.refresh();
      expect(calls, 2);
      q.dispose();
    });

    test('keep() applies a fixed condition', () async {
      final q = LocalQuery(api: api(), path: '/x', searchKeys: const [], keep: (r) => r['collectionStatus'] == 'Recorded');
      await q.load();
      expect(q.rows.single['donationCode'], 'DN-1');
      q.dispose();
    });
  });

  group('request timeline', () {
    test('marks reached steps and the current one', () {
      final steps = requestTimeline({
        'status': 'Approved',
        'requestDate': '2026-05-01T00:00:00Z',
        'statusHistory': [
          {'to': 'Submitted', 'at': '2026-05-01T00:00:00Z'},
          {'from': 'Submitted', 'to': 'UnderReview', 'at': '2026-05-02T00:00:00Z'},
          {'from': 'UnderReview', 'to': 'Approved', 'at': '2026-05-03T00:00:00Z'},
        ],
      });
      expect(steps.where((s) => s.done).map((s) => s.label), [requestLabel('Submitted'), requestLabel('UnderReview')]);
      expect(steps.singleWhere((s) => s.current).label, requestLabel('Approved'));
    });

    test('shows correction and rejection where they happened', () {
      final steps = requestTimeline({
        'status': 'Rejected',
        'statusHistory': [
          {'to': 'Submitted', 'at': '2026-05-01T00:00:00Z'},
          {'from': 'Submitted', 'to': 'UnderReview', 'at': '2026-05-02T00:00:00Z'},
          {'from': 'UnderReview', 'to': 'ForCorrection', 'at': '2026-05-03T00:00:00Z', 'note': 'Attach prescription'},
          {'from': 'ForCorrection', 'to': 'Rejected', 'at': '2026-05-09T00:00:00Z', 'note': 'No reply'},
        ],
      });
      expect(steps.any((s) => s.label == requestLabel('ForCorrection') && s.note == 'Attach prescription'), isTrue);
      expect(steps.last.failed, isTrue);
      expect(steps.last.note, 'No reply');
      expect(steps.any((s) => s.current), isFalse);
    });
  });
}
