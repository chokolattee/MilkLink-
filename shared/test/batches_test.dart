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

Map<String, dynamic> donation(num ml, {String donor = 'DN-1', bool eligible = true}) =>
    {'_id': 'd$ml', 'donationCode': 'DO-$ml', 'totalVolumeMl': ml, 'eligible': eligible, 'donor': {'donorCode': donor}};

void main() {
  group('batch selection', () {
    test('whole donation records total their actual volumes', () {
      expect(batchSelectionErrors([donation(1500), donation(1200)]), isEmpty);
      expect(batchSelectionTotalMl([donation(1500), donation(1200)]), 2700);
    });
    test('the approved limit applies only when the server sends one', () {
      expect(batchSelectionErrors([donation(9000), donation(9000)]), isEmpty);
      expect(batchSelectionErrors([donation(9000)], maxMl: 5000).join(), contains('5000'));
    });
    test('empty or ineligible selections are rejected', () {
      expect(batchSelectionErrors(const []), isNotEmpty);
      expect(batchSelectionErrors([donation(100, eligible: false)]), isNotEmpty);
    });
    test('every mother in a pooled batch is listed once', () {
      expect(batchSelectionDonors([donation(1, donor: 'A'), donation(2, donor: 'B'), donation(3, donor: 'A')]), ['A', 'B']);
    });
    test('donor references show names only when the server sent them', () {
      expect(donorReferenceText({'donorCode': 'DN-1', 'maskedName': 'M. S.'}), 'DN-1 · M. S.');
      expect(donorReferenceText({'donorCode': 'DN-1', 'firstName': 'Maria', 'lastName': 'Santos'}), 'DN-1 · Maria Santos');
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
