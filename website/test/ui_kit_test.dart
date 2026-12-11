import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_website/features/apply/form_fields.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

void main() {
  test('browser widths map to window classes', () {
    expect(Breakpoints.of(360), WindowClass.compact);
    expect(Breakpoints.of(600), WindowClass.medium);
    expect(Breakpoints.of(1023), WindowClass.medium);
    expect(Breakpoints.of(1024), WindowClass.expanded);
    expect(Breakpoints.of(1440), WindowClass.large);
  });

  test('blank signature pad counts as empty', () {
    final pad = SignatureController();
    expect(pad.isEmpty, isTrue);
    pad.dispose();
  });

  testWidgets('website field pairs sit side by side', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: WebTheme.light(),
      home: const Scaffold(body: FormTwoColumn(left: Text('L'), right: Text('R'))),
    ));
    expect(tester.getTopLeft(find.text('L')).dy, tester.getTopLeft(find.text('R')).dy);
    expect(tester.getTopLeft(find.text('R')).dx, greaterThan(tester.getTopLeft(find.text('L')).dx));
  });
}
