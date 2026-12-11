import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/navigation/web_nav.dart';
import 'package:milklink_website/portal/web_portal_shell.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

AuthController signedIn(String role) => AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore()))
  ..updateUser({
    '_id': 'u1',
    'fullName': 'Ana Santos',
    'username': 'asantos1234',
    'role': role == 'Donor' || role == 'Recipient' ? 'User' : role,
    if (role == 'Donor') 'donor': 'd1',
    if (role == 'Recipient') 'recipient': 'r1',
    'accountStatus': 'Active',
    'permissions': const <String>[],
    'mustChangePassword': false,
    'activationRequired': false,
    'emailNotifications': {'enabled': false},
  });

void main() {
  test('donor header links follow the landing page order', () {
    final links = memberHeaderLinks(signedIn('Donor').user!).map((l) => l.label).toList();
    expect(links, ['Home', 'Donations', 'Events', 'Announcements', 'Articles']);
  });

  test('recipient header links lead with milk requests', () {
    final links = memberHeaderLinks(signedIn('Recipient').user!).map((l) => l.label).toList();
    expect(links, ['Home', 'Milk Requests', 'Events', 'Announcements', 'Articles']);
  });

  testWidgets('donors get the website header, not the sidebar', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: WebTheme.light(),
      home: WebPortalShell(auth: signedIn('Donor'), location: '/app/home', child: const Text('page body')),
    ));
    expect(find.text('Announcements'), findsOneWidget);
    expect(find.byTooltip('Collapse sidebar'), findsNothing);
    expect(find.byType(MemberSite), findsOneWidget);
  });
}
