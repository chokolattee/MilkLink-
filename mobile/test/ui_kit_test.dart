import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/features/apply/form_fields.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

void main() {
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
