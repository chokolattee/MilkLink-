import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:milklink_shared/milklink_shared.dart';

Future<AuthController> signedIn({String role = 'Staff', List<String> permissions = const []}) async {
  final user = {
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
  final client = MockClient((req) async =>
      http.Response(jsonEncode({'success': true, 'data': {'accessToken': 'a', 'refreshToken': 'r', 'user': user}}), 200));
  final auth = AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore(), httpClient: client));
  await auth.login('asantos1234', 'pw');
  return auth;
}

void main() {
  group('storage transfer targets', () {
    test('mixed selections only offer moves allowed for every item', () {
      expect(commonTargets(['PendingScreening', 'Quarantine']).toSet(), {'Quarantine', 'AwaitingPasteurization', 'Disposed'});
    });
    test('quarantine cannot go back to pending screening', () {
      expect(commonTargets(['Quarantine']), isNot(contains('PendingScreening')));
    });
    test('unknown statuses offer nothing', () {
      expect(commonTargets(['Disposed']), isEmpty);
      expect(commonTargets(const []), isEmpty);
    });
  });

  group('collection form', () {
    test('bag volume must be a positive number', () {
      expect(bagVolumeError(''), isNotNull);
      expect(bagVolumeError('abc'), isNotNull);
      expect(bagVolumeError('0'), isNotNull);
      expect(bagVolumeError('-5'), isNotNull);
      expect(bagVolumeError('120'), isNull);
      expect(bagVolumeError('85.5'), isNull);
    });
    test('volumes are formatted in mL', () {
      expect(formatMl(120), '120 mL');
      expect(formatMl(85.5), '85.5 mL');
    });
  });

  group('Phase 5 route guards', () {
    test('donors reach only their own donations page', () async {
      final donor = await signedIn(role: 'Donor');
      expect(authRedirect(donor, '/app/my-donations'), isNull);
      expect(authRedirect(donor, '/app/schedules'), '/app/home');
      expect(authRedirect(donor, '/app/donations'), '/app/home');
      expect(authRedirect(donor, '/app/storage'), '/app/home');
    });
    test('collection staff reach schedules and the collection form', () async {
      final staff = await signedIn(permissions: ['collection.manage']);
      expect(authRedirect(staff, '/app/schedules'), isNull);
      expect(authRedirect(staff, '/app/collections/new'), isNull);
      expect(authRedirect(staff, '/app/donations/abc'), isNull);
      expect(authRedirect(staff, '/app/storage-units'), '/app/home');
      expect(authRedirect(staff, '/app/my-donations'), '/app/home');
    });
    test('storage units are admin only', () async {
      final storage = await signedIn(permissions: ['storage.manage']);
      expect(authRedirect(storage, '/app/storage'), isNull);
      expect(authRedirect(storage, '/app/storage-units'), '/app/home');
      final admin = await signedIn(role: 'Admin');
      expect(authRedirect(admin, '/app/storage-units'), isNull);
    });
  });
}
