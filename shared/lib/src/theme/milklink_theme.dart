import 'package:flutter/material.dart';

import '../design/tokens.dart';
import 'milklink_colors.dart';

/// Brand theme shared by mobile and website. Only colours, typography and
/// component styling live here; layouts belong to each platform.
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

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: MilkLinkColors.primary,
      primary: MilkLinkColors.primary,
      secondary: MilkLinkColors.secondary,
      tertiary: MilkLinkColors.accent,
      error: MilkLinkColors.error,
      surface: MilkLinkColors.background,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: fontFamily,
      textTheme: textTheme,
      scaffoldBackgroundColor: MilkLinkColors.background,
      appBarTheme: const AppBarTheme(
        backgroundColor: MilkLinkColors.primary,
        foregroundColor: Colors.white,
        elevation: 0,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: MilkLinkColors.paleBlue.withValues(alpha: 0.4),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: MilkLinkColors.primary,
          foregroundColor: Colors.white,
          minimumSize: const Size(64, minTouchTarget),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: Colors.white,
        indicatorColor: MilkLinkColors.paleBlue,
        labelTextStyle: WidgetStateProperty.all(const TextStyle(fontSize: 12, fontWeight: FontWeight.w500)),
      ),
      dividerTheme: DividerThemeData(color: MilkLinkColors.paleBlue.withValues(alpha: 0.9), space: 1),
    );
  }
}
