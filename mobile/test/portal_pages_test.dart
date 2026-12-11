import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/app/mobile_pages.dart';
import 'package:milklink_mobile/components/local_fetch.dart';
import 'package:milklink_mobile/components/record_list.dart';
import 'package:milklink_mobile/features/donor/donor_pages.dart';
import 'package:milklink_mobile/features/operations/batch_mobile.dart';
import 'package:milklink_mobile/features/operations/collection_mobile.dart';
import 'package:milklink_mobile/features/operations/storage_mobile.dart';
import 'package:milklink_mobile/features/staff/staff_home.dart';
import 'package:milklink_mobile/features/staff/staff_request_pages.dart';
import 'package:milklink_mobile/navigation/mobile_nav.dart';
import 'package:milklink_shared/milklink_shared.dart';

Map<String, dynamic> userJson(String role) => {
      '_id': 'u1',
      'fullName': 'Ana Santos',
      'username': 'asantos1234',
      // Shorthand: 'Donor'/'Recipient' means a User account with that linked profile.
      'role': role == 'Donor' || role == 'Recipient' ? 'User' : role,
      if (role == 'Donor') 'donor': 'd1',
      if (role == 'Recipient') 'recipient': 'r1',
      'accountStatus': 'Active',
      'permissions': const <String>[],
      'mustChangePassword': false,
      'activationRequired': false,
      'emailNotifications': {'enabled': false},
    };

AppUser user(String role) => AppUser.fromJson(userJson(role));

final rows = [
  {'_id': '1', 'donationCode': 'DN-3', 'collectionDate': '2026-03-01', 'totalVolumeMl': 300, 'collectionStatus': 'Received'},
  {'_id': '2', 'donationCode': 'DN-1', 'collectionDate': '2026-01-01', 'totalVolumeMl': 100, 'collectionStatus': 'Recorded'},
  {'_id': '3', 'donationCode': 'DN-2', 'collectionDate': '2026-02-01', 'totalVolumeMl': 200, 'collectionStatus': 'Received'},
  {'_id': '4', 'donationCode': 'DN-4', 'collectionDate': null, 'totalVolumeMl': 50, 'collectionStatus': 'Cancelled'},
];

void main() {
  group('localPage', () {
    test('sorts newest first with missing values last, and pages', () {
      final r = localPage(rows, {'page': '1', 'limit': '2', 'sort': '-collectionDate'});
      expect(asMaps(r.data).map((x) => x['donationCode']), ['DN-3', 'DN-2']);
      expect(r.meta!['total'], 4);
      final last = localPage(rows, {'page': '2', 'limit': '2', 'sort': '-collectionDate'});
      expect(asMaps(last.data).map((x) => x['donationCode']), ['DN-1', 'DN-4']);
    });

    test('filters, searches and keeps', () {
      expect(localPage(rows, {'collectionStatus': 'Received'}).meta!['total'], 2);
      expect(asMaps(localPage(rows, {'q': 'dn-2'}, searchKeys: const ['donationCode']).data).single['_id'], '3');
      expect(localPage(rows, {}, keep: (r) => r['collectionStatus'] != 'Cancelled').meta!['total'], 3);
      expect(asMaps(localPage(rows, {'sort': 'totalVolumeMl'}).data).first['donationCode'], 'DN-4');
    });

    test('a page past the end is empty, not an error', () {
      final r = localPage(rows, {'page': '9', 'limit': '20'});
      expect(asMaps(r.data), isEmpty);
      expect(r.meta!['total'], 4);
    });
  });

  test('localFetch loads once per refresh and slices later pages from the copy', () async {
    var calls = 0;
    final q = MobileListQuery(
      fetch: localFetch(() async {
        calls++;
        return [for (var i = 0; i < 45; i++) {'_id': '$i'}];
      }),
      pageSize: 20,
    );
    await q.refresh();
    await q.loadMore();
    await q.loadMore();
    expect(q.rows.length, 45);
    expect(calls, 1);
    await q.refresh();
    expect(calls, 2);
    q.dispose();
  });

  group('donations', () {
    test('in progress means not received yet, or received and awaiting screening', () {
      expect(donationInProgress({'collectionStatus': 'Recorded', 'screeningStatus': 'Pending'}), isTrue);
      expect(donationInProgress({'collectionStatus': 'Received', 'screeningStatus': 'Pending'}), isTrue);
      expect(donationInProgress({'collectionStatus': 'Received', 'screeningStatus': 'Cleared'}), isFalse);
      expect(donationInProgress({'collectionStatus': 'Cancelled', 'screeningStatus': 'Pending'}), isFalse);
    });

    test('timeline marks screening as current after receiving, and failure as failed', () {
      final received = donationTimeline({'collectionStatus': 'Received', 'screeningStatus': 'Pending'});
      expect(received[1].done, isTrue);
      expect(received[2].current, isTrue);
      final failed = donationTimeline({'collectionStatus': 'Received', 'screeningStatus': 'Failed'});
      expect(failed.last.failed, isTrue);
      final cancelled = donationTimeline({'collectionStatus': 'Cancelled', 'screeningStatus': 'Pending'});
      expect(cancelled[1].failed, isTrue);
      expect(cancelled[2].current, isFalse);
    });
  });

  group('mobile pages (UI-5a)', () {
    test('every donor and recipient tab and hub page has a mobile screen', () {
      for (final u in [user('Donor'), user('Recipient')]) {
        final nav = mobileNav(u);
        for (final m in [...nav.tabs, ...nav.hubModules]) {
          expect(mobilePages.containsKey(m.path), isTrue, reason: '${u.role}: ${m.path}');
        }
      }
    });

    test('staff and admin pages (UI-5b-1) are mobile screens', () {
      expect(mobilePages.keys, containsAll([
        Modules.approvals.path, Modules.recipients.path, '${Modules.recipients.path}/:id', Modules.requests.path,
        Modules.requestHistory.path, '/app/requests/:id', '/app/applications/:kind', '/app/applications/:kind/:id',
      ]));
    });

    test('approved quantity may not exceed the assessed quantity', () {
      expect(approvedQuantityError('500', 400), isNotNull);
      expect(approvedQuantityError('400', 400), isNull);
      expect(approvedQuantityError('0', null), isNotNull);
      expect(approvedQuantityError('abc', null), isNotNull);
    });

    test('home queues only link to pages the phone has', () {
      expect(mobileTarget('/app/requests?status=Submitted'), isNotNull);
      expect(mobileTarget('/app/laboratory'), isNotNull); // UI-5b-2
      expect(mobileTarget('/app/outposts'), isNull);
    });

    test('every staff and admin module on the phone has a mobile screen (UI-5b-2)', () {
      // UI-6: no legacy shared screens remain.
      for (final u in [
        user('Admin'),
        AppUser.fromJson({...userJson('Staff'), 'permissions': ['collection.manage', 'storage.manage', 'inventory.manage', 'laboratory.manage',
          'pasteurization.manage', 'delivery.manage', 'requests.manage', 'recipients.manage', 'donors.manage']}),
      ]) {
        final nav = mobileNav(u);
        for (final m in [...nav.tabs, ...nav.hubModules]) {
          if (m == nav.hub) continue;
          final covered = mobilePages.containsKey(m.path) || m.path.startsWith('/app/applications/');
          expect(covered, isTrue, reason: '${u.role}: ${m.path}');
        }
      }
    });

    test('batch steps follow the stage and the permission', () {
      AppUser staff(List<String> p) => AppUser.fromJson({...userJson('Staff'), 'permissions': p});
      expect(batchNextStep('PrePasteurizationTesting', staff(['laboratory.manage']))?.$2, 'pre-pasteurization');
      expect(batchNextStep('PrePasteurizationTesting', staff(['pasteurization.manage'])), isNull);
      expect(batchNextStep('Cooling', staff(['pasteurization.manage']))?.$5, isTrue); // needs a freezer
      expect(batchNextStep('PendingApproval', staff(['pasteurization.manage', 'laboratory.manage'])), isNull); // admins only
      expect(batchNextStep('PendingApproval', user('Admin'))?.$6, isTrue);
      expect(batchNextStep('Approved', user('Admin')), isNull);
    });

    test('a transfer starts only for movable items with a common target', () {
      expect(transferStartError([{'status': 'Disposed'}]), isNotNull);
      expect(transferStartError([{'status': 'PendingScreening', 'pendingTransfer': {'toStatus': 'Quarantine'}}]), isNotNull);
      final first = storageTransitions.keys.firstWhere((s) => (storageTransitions[s] ?? const []).isNotEmpty);
      expect(transferStartError([{'status': first}]), isNull);
    });

    test('the collection form link carries the schedule and donor', () {
      expect(collectionFormPath(scheduleId: 's1', donorId: 'd1'), '/app/collections/new?scheduleId=s1&donorId=d1');
      expect(collectionFormPath(), '/app/collections/new');
    });

    test('application decisions other than approval and starting review need a reason', () {
      expect(applicationDecisionNeedsReason('Approved'), isFalse);
      expect(applicationDecisionNeedsReason('UnderReview'), isFalse);
      expect(applicationDecisionNeedsReason('Rejected'), isTrue);
      expect(applicationDecisionNeedsReason('ForCorrection'), isTrue);
      expect(applicationTransitions['Approved'], isEmpty);
    });

    test('UI-6: every catalogued page has a mobile route; website-only ones explain where to go', () {
      for (final m in Modules.all) {
        if (m == Modules.profile || m == Modules.more) continue;
        final covered = mobilePages.containsKey(m.path) || m.path.startsWith('/app/applications/');
        expect(covered, isTrue, reason: m.path);
      }
      expect(Modules.users.platform, ModulePlatform.website);
      expect(Modules.reports.platform, ModulePlatform.website);
    });

    test('fixed paths come before the request :id pattern', () {
      final keys = mobilePages.keys.toList();
      expect(keys.indexOf(Modules.myRequestHistory.path), lessThan(keys.indexOf('${Modules.myRequests.path}/:id')));
    });

    test('recipients may open their own request page; donors may not', () {
      AuthController signedIn(String role) =>
          AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore()))..updateUser(userJson(role));
      expect(authRedirect(signedIn('Recipient'), '/app/my-requests/abc'), isNull);
      expect(authRedirect(signedIn('Donor'), '/app/my-requests/abc'), '/app/home');
      expect(authRedirect(signedIn('Donor'), '/app/my-schedule'), isNull);
    });
  });
}
