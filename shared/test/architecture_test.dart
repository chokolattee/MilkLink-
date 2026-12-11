import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The shared package holds no UI: screens, widgets, navigation and ThemeData
/// belong to `mobile/` and `website/`, so a change in one app cannot change the other.
void main() {
  test('shared/lib declares no widgets, screens or themes', () {
    final offenders = <String>[];
    final widget = RegExp(r'extends\s+(StatelessWidget|StatefulWidget|State<|CustomPainter)|ThemeData\s*\(');
    // MilkLinkApp is the one allowed widget: a non-visual bootstrap that wires
    // auth and routing, and takes every page and the theme from the app.
    const allowed = {'MilkLinkApp extends StatefulWidget', '_MilkLinkAppState extends State<MilkLinkApp>'};
    for (final f in Directory('lib').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      for (final line in f.readAsLinesSync()) {
        final code = line.trimLeft();
        if (code.startsWith('//')) continue;
        if (widget.hasMatch(code) && !allowed.any(code.contains)) offenders.add('${f.path}: $code');
      }
    }
    expect(offenders, isEmpty, reason: 'UI belongs in mobile/ or website/');
  });

  test('shared/lib has no ui or screens folder', () {
    expect(Directory('lib/src/ui').existsSync(), isFalse);
    expect(Directory('lib/src/ui/screens').existsSync(), isFalse);
  });
}
