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
    test('daily volume and days are required', () {
      expect(requestFormError(type: 'Outpatient', daily: '', days: '3'), isNotNull);
      expect(requestFormError(type: 'Outpatient', daily: '100', days: '0'), isNotNull);
      expect(requestFormError(type: 'Outpatient', daily: '100', days: '91'), isNotNull);
      expect(requestFormError(type: 'Outpatient', daily: '100', days: '3'), isNull);
    });
    test('inpatient requests need facility and ward', () {
      expect(requestFormError(type: 'Inpatient', daily: '100', days: '3'), isNotNull);
      expect(requestFormError(type: 'Inpatient', daily: '100', days: '3', facility: 'PCGH', ward: 'NICU'), isNull);
    });
    test('milk assessment totals match the backend', () {
      expect(milkAssessmentTotals(volume: 300, unit: 'mL', frequency: 'PerDay', days: 7).totalMl, 2100);
      expect(milkAssessmentTotals(volume: 30, unit: 'mL', frequency: 'PerFeeding', feedingsPerDay: 8, days: 10).totalMl, 2400);
      expect(milkAssessmentTotals(volume: 0.5, unit: 'L', frequency: 'PerDay', days: 2).totalMl, 1000);
      expect(milkAssessmentTotals(volume: 1, unit: 'L', frequency: 'Other', dailyVolumeMl: 250, days: 4).totalMl, 1000);
      expect(milkAssessmentTotals(volume: 30, unit: 'mL', frequency: 'PerFeeding', days: 4).totalMl, isNull);
    });
    test('reservation volumes from Stage D batches must match the request', () {
      final available = {'b1': 300, 'b2': 500};
      expect(reservationErrors({'b1': 300, 'b2': 200}, available, 500), isEmpty);
      expect(reservationErrors({'b1': 300}, available, 500).join(), contains('200 mL short'));
      expect(reservationErrors({'b1': 400, 'b2': 100}, available, 500).join(), contains('Only 300 mL'));
      expect(reservationErrors({'b2': 500, 'b1': 100}, available, 500).join(), contains('more than'));
      expect(reservationErrors({}, available, 500), isNotEmpty);
    });
    test('total is daily times days', () {
      expect(requestTotalMl(120, 5), 600);
      expect(requestTotalMl('', 5), 0);
    });
    test('only admins cancel; statuses are the TCHMB four', () {
      expect(recipientCancellable, isEmpty);
      expect(requestStatusLabels.keys, ['Pending', 'Reserved', 'Done', 'Canceled']);
    });
    test('timeline shows dispensing before done', () {
      final steps = requestTimeline({
        'status': 'Reserved',
        'requestDate': '2026-06-01T00:00:00Z',
        'reservation': {'reservedAt': '2026-06-02T00:00:00Z'},
        'dispensing': {'releaseDate': '2026-06-03T00:00:00Z'},
      });
      expect(steps.map((s) => s.label), ['Pending', 'Reserved', 'Dispensed', 'Done']);
      expect(steps[2].done, isTrue);
      expect(steps[3].current, isTrue);
      final canceled = requestTimeline({'status': 'Canceled', 'cancellation': {'reason': 'No longer needed'}});
      expect(canceled.last.failed, isTrue);
      expect(canceled.last.note, 'No longer needed');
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
