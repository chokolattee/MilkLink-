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
  group('request form', () {
    test('quantity is required and positive', () {
      expect(requestFormError(type: 'Outpatient', quantity: ''), isNotNull);
      expect(requestFormError(type: 'Outpatient', quantity: '0'), isNotNull);
      expect(requestFormError(type: 'Outpatient', quantity: '300'), isNull);
    });
    test('inpatient requests need facility and ward', () {
      expect(requestFormError(type: 'Inpatient', quantity: '300'), isNotNull);
      expect(requestFormError(type: 'Inpatient', quantity: '300', facility: 'PCGH', ward: 'NICU'), isNull);
    });
    test('families cannot cancel once milk is prepared', () {
      expect(recipientCancellable, isNot(contains('ReadyForRelease')));
      expect(recipientCancellable, contains('WaitingForMilkAvailability'));
    });
  });

  group('request route guards', () {
    test('recipients see their own requests and may open a detail page', () async {
      final r = await signedIn(role: 'Recipient');
      expect(authRedirect(r, '/app/my-requests'), isNull);
      expect(authRedirect(r, '/app/requests/abc'), isNull);
      expect(authRedirect(r, '/app/requests'), '/app/home');
    });
    test('delivery staff see the request list', () async {
      final d = await signedIn(permissions: ['delivery.manage']);
      expect(authRedirect(d, '/app/requests'), isNull);
      expect(authRedirect(d, '/app/my-requests'), '/app/home');
    });
    test('staff without request permissions are kept out', () async {
      final c = await signedIn(permissions: ['collection.manage']);
      expect(authRedirect(c, '/app/requests/abc'), '/app/home');
    });
  });
}
