import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/features/apply/form_fields.dart';
import 'package:milklink_mobile/ui_kit/assistant_launcher.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';
import 'package:milklink_shared/milklink_shared.dart';

AppUser assistantUser({String role = 'User', String? donorId, String? recipientId}) => AppUser(
      id: 'u1',
      fullName: 'Test User',
      username: 'testuser',
      role: role,
      accountStatus: 'Active',
      permissions: const [],
      mustChangePassword: false,
      activationRequired: false,
      emailNotificationsEnabled: false,
      donorId: donorId,
      recipientId: recipientId,
    );

void main() {
  test('mobile assistant is limited to donor and recipient accounts', () {
    expect(AssistantLauncher.allowedForUser(null), isFalse);
    expect(AssistantLauncher.allowedForUser(assistantUser()), isFalse);
    expect(AssistantLauncher.allowedForUser(assistantUser(role: 'Staff', donorId: 'd1')), isFalse);
    expect(AssistantLauncher.allowedForUser(assistantUser(donorId: 'd1')), isTrue);
    expect(AssistantLauncher.allowedForUser(assistantUser(recipientId: 'r1')), isTrue);
  });

  test('blank signature pad counts as empty', () {
    final pad = SignatureController();
    expect(pad.isEmpty, isTrue);
    pad.dispose();
  });

  testWidgets('phone field pairs always stack, even on a wide screen', (tester) async {
    tester.view.physicalSize = const Size(1200, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: MobileTheme.light(),
      home: const Scaffold(body: FormTwoColumn(left: Text('L'), right: Text('R'))),
    ));
    expect(tester.getTopLeft(find.text('R')).dy, greaterThan(tester.getTopLeft(find.text('L')).dy));
  });
}
