import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/app/mobile_shell.dart';
import 'package:milklink_mobile/navigation/mobile_nav.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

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

AuthController signedIn(String role, [List<String> permissions = const []]) =>
    AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore()))..updateUser(userJson(role, permissions));

Future<void> pumpShell(WidgetTester tester, AuthController auth, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
    theme: MobileTheme.light(),
    home: MobileShell(auth: auth, location: '/app/home', child: const Text('page body')),
  ));
  await tester.pump();
}

void main() {
  final roles = <String, AuthController Function()>{
    'Donor': () => signedIn('Donor'),
    'Recipient': () => signedIn('Recipient'),
    'Staff': () => signedIn('Staff', ['requests.manage', 'recipients.manage']),
    'Lab staff': () => signedIn('Staff', ['laboratory.manage']),
    'Admin': () => signedIn('Admin'),
  };

  for (final e in roles.entries) {
    testWidgets('${e.key}: phone shows every tab label and the page', (tester) async {
      final auth = e.value();
      await pumpShell(tester, auth, const Size(390, 844));
      expect(find.text('page body'), findsOneWidget);
      for (final m in mobileNav(auth.user!).tabs) {
        expect(find.text(mobileTabLabels[m.key]!), findsWidgets, reason: m.key);
      }
      expect(tester.takeException(), isNull); // no overflow on a small phone
    });

    testWidgets('${e.key}: tablet layout renders without overflow', (tester) async {
      await pumpShell(tester, e.value(), const Size(1024, 768));
      expect(find.text('page body'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('tab buttons meet the 48 dp touch target and have labels for screen readers', (tester) async {
    final auth = signedIn('Donor');
    await pumpShell(tester, auth, const Size(390, 844));
    final handle = tester.ensureSemantics();
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    handle.dispose();
  });
}
