import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Android theme: MilkLink brand colours and Poppins type, styled for
/// phones (blue app bar, 48 dp touch targets, bottom navigation bar).
class MobileTheme {
  MobileTheme._();

  /// Width from which the app shows a navigation rail instead of the bottom
  /// bar (phones in landscape, Android tablets).
  static const double railWidth = 600;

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
      fontFamily: MilkLinkTheme.fontFamily,
      textTheme: MilkLinkTheme.textTheme,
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
