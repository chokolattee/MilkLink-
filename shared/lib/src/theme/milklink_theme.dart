import 'package:flutter/material.dart' show TextTheme, TextStyle, FontWeight;

import 'milklink_colors.dart';

/// Brand typography shared by mobile and website: the Poppins family and the
/// MilkLink type scale. Each app builds its own ThemeData (component styling)
/// from these values in its UI kit.
class MilkLinkTheme {
  MilkLinkTheme._();

  /// Poppins is bundled in this package, so apps refer to it with the package prefix.
  static const fontFamily = 'packages/milklink_shared/Poppins';

  static const textTheme = TextTheme(
    displaySmall: TextStyle(fontSize: 34, fontWeight: FontWeight.w700, color: MilkLinkColors.heading, height: 1.2),
    headlineMedium: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, color: MilkLinkColors.heading, height: 1.25),
    headlineSmall: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: MilkLinkColors.heading),
    titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w600, color: MilkLinkColors.heading),
    titleMedium: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: MilkLinkColors.heading),
    titleSmall: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: MilkLinkColors.heading),
    bodyLarge: TextStyle(fontSize: 16, color: MilkLinkColors.text, height: 1.5),
    bodyMedium: TextStyle(fontSize: 14, color: MilkLinkColors.text, height: 1.45),
    bodySmall: TextStyle(fontSize: 12, color: MilkLinkColors.text),
    labelLarge: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
    labelMedium: TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
  );
}
