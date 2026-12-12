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
    ).copyWith(
      // Every container and tint is a blue shade, so Material widgets
      // (chips, segmented buttons, menus, selected rows) stay on palette.
      primaryContainer: MilkLinkColors.lightBlue,
      onPrimaryContainer: MilkLinkColors.navy,
      secondaryContainer: MilkLinkColors.lightBlue,
      onSecondaryContainer: MilkLinkColors.navy,
      tertiaryContainer: MilkLinkColors.lightBlue,
      onTertiaryContainer: MilkLinkColors.navy,
      surfaceContainerHighest: MilkLinkColors.paleBlue,
      surfaceContainerHigh: MilkLinkColors.paleBlue,
      surfaceContainer: MilkLinkColors.paleBlue,
      onSurface: MilkLinkColors.navy,
      onSurfaceVariant: MilkLinkColors.text,
      outline: MilkLinkColors.border,
      outlineVariant: MilkLinkColors.lightBlue,
    );

    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: MilkLinkTheme.fontFamily,
      textTheme: MilkLinkTheme.textTheme,
      scaffoldBackgroundColor: MilkLinkColors.background,
      textSelectionTheme: const TextSelectionThemeData(
        cursorColor: MilkLinkColors.primary,
        selectionColor: MilkLinkColors.lightBlue,
        selectionHandleColor: MilkLinkColors.primary,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(color: MilkLinkColors.primary, linearTrackColor: MilkLinkColors.lightBlue),
      snackBarTheme: const SnackBarThemeData(backgroundColor: MilkLinkColors.navy, contentTextStyle: TextStyle(color: Colors.white)),
      appBarTheme: const AppBarTheme(
        backgroundColor: MilkLinkColors.navy,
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
