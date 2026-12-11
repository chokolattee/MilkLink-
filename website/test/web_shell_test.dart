import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';
import 'package:milklink_website/portal/web_portal_shell.dart';

AuthController signedIn(String role, [List<String> permissions = const []]) =>
    AuthController(ApiClient(baseUrl: 'http://x', tokenStore: MemoryTokenStore()))
      ..updateUser({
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
      });

void main() {
  final roles = <String, AuthController Function()>{
    'Donor': () => signedIn('Donor'),
    'Recipient': () => signedIn('Recipient'),
    'Staff': () => signedIn('Staff', ['requests.manage', 'collection.manage']),
    'Admin': () => signedIn('Admin'),
  };

  for (final size in const [Size(1440, 900), Size(1024, 768), Size(600, 900)]) {
    for (final e in roles.entries) {
      testWidgets('${e.key} at ${size.width.toInt()} px: portal frame renders without overflow', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          theme: WebTheme.light(),
          home: WebPortalShell(auth: e.value(), location: '/app/home', child: const Text('page body')),
        ));
        await tester.pump();
        expect(find.text('page body'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  test('the website never lists mobile-only modules', () {
    for (final m in Modules.forPlatform(ModulePlatform.website)) {
      expect(m.platform, isNot(ModulePlatform.mobile), reason: m.key);
    }
  });
}
