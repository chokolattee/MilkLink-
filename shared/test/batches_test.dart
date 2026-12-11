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

Map<String, dynamic> bag(num ml) => {'_id': 'b$ml', 'bagCode': 'B$ml', 'currentVolumeMl': ml};

void main() {
  group('bottle planning', () {
    test('valid bottle', () {
      expect(plannedBottleErrors([PlannedBottle([bag(150), bag(100)], 250)]), isEmpty);
    });
    test('over 250 mL or over the bags is rejected', () {
      expect(plannedBottleErrors([PlannedBottle([bag(150), bag(120)], 260)]).join(), contains('250'));
      expect(plannedBottleErrors([PlannedBottle([bag(100)], 120)]).join(), contains('more than its bags'));
    });
    test('capacity is 46 bottles', () {
      final many = List.generate(47, (_) => PlannedBottle([bag(10)], 10));
      expect(plannedBottleErrors(many).join(), contains('46'));
    });
    test('empty batch is rejected', () {
      expect(plannedBottleErrors(const []), isNotEmpty);
    });
  });

  group('released inventory moves', () {
    test('expired bottles can only be disposed', () {
      expect(commonTargets(['Expired']), ['Disposed']);
    });
    test('released bottles can move freezer', () {
      expect(commonTargets(['Released']), contains('Released'));
    });
  });

  group('batch route guards', () {
    test('laboratory staff can view but not create batches', () async {
      final lab = await signedIn(permissions: ['laboratory.manage']);
      expect(authRedirect(lab, '/app/batches'), isNull);
      expect(authRedirect(lab, '/app/batches/abc'), isNull);
      expect(authRedirect(lab, '/app/batches/new'), '/app/home');
    });
    test('pasteurization staff can create batches', () async {
      final staff = await signedIn(permissions: ['pasteurization.manage']);
      expect(authRedirect(staff, '/app/batches/new'), isNull);
    });
    test('donors cannot open batches', () async {
      final donor = await signedIn(role: 'Donor');
      expect(authRedirect(donor, '/app/batches'), '/app/home');
    });
  });
}
