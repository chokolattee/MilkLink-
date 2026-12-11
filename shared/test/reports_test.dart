import 'dart:convert';

import 'package:flutter/material.dart';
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
  group('report query', () {
    final range = DateTimeRange(start: DateTime(2026, 6, 1), end: DateTime(2026, 6, 30));

    test('sends the range as plain days', () {
      final q = reportQuery(range: range, supported: const [], values: const {});
      expect(q, {'from': '2026-06-01', 'to': '2026-06-30'});
    });

    test('keeps only filters the report supports, trimmed and non-empty', () {
      final q = reportQuery(
        range: range,
        supported: const ['facility', 'status'],
        values: const {'facility': ' PCGH ', 'status': '', 'donor': 'DN-1'},
      );
      expect(q['facility'], 'PCGH');
      expect(q.containsKey('status'), isFalse);
      expect(q.containsKey('donor'), isFalse);
    });

    test('every filter has a label', () {
      for (final f in ['facility', 'outpost', 'donor', 'recipient', 'staff', 'batch', 'status']) {
        expect(reportFilterLabels[f], isNotNull);
      }
    });
  });

  group('report cells', () {
    test('format numbers, percents and blanks', () {
      expect(reportCell(120.0, 'number'), '120');
      expect(reportCell(12.5, 'number'), '12.5');
      expect(reportCell(66.666, 'percent'), '66.7%');
      expect(reportCell(null, 'percent'), '');
      expect(reportCell('Released', null), 'Released');
    });
  });

  group('report route guard', () {
    test('admins and staff with a permission may open reports', () async {
      expect(authRedirect(await signedIn(role: 'Admin'), '/app/reports'), isNull);
      expect(authRedirect(await signedIn(permissions: ['laboratory.manage']), '/app/reports'), isNull);
    });

    test('donors, recipients and staff without permissions are sent home', () async {
      expect(authRedirect(await signedIn(role: 'Donor'), '/app/reports'), '/app/home');
      expect(authRedirect(await signedIn(role: 'Recipient'), '/app/reports'), '/app/home');
      expect(authRedirect(await signedIn(), '/app/reports'), '/app/home');
    });
  });
}
