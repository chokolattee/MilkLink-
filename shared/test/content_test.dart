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
  group('content helpers', () {
    test('event capacity text', () {
      expect(eventCapacity({'registeredCount': 3, 'participantLimit': 10}), '3 / 10 registered');
      expect(eventCapacity({'registeredCount': 3}), '3 registered');
    });
    test('cover url only from a public file', () {
      expect(coverUrl({'coverImage': {'secureUrl': 'https://x/y.jpg'}}), 'https://x/y.jpg');
      expect(coverUrl({'coverImage': null}), isNull);
    });
  });

  group('content route guards', () {
    test('everyone signed in reads news; only admins manage content', () async {
      final donor = await signedIn(role: 'Donor');
      expect(authRedirect(donor, '/app/news'), isNull);
      expect(authRedirect(donor, '/app/content'), '/app/home');
      final admin = await signedIn(role: 'Admin');
      expect(authRedirect(admin, '/app/content'), isNull);
    });
  });
}
