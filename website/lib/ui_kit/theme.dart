import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Website theme: MilkLink brand colours and Poppins type, styled for
/// desktop and laptop browsers (white app bars, roomier controls).
class WebTheme {
  WebTheme._();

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
      hoverColor: MilkLinkColors.paleBlue,
      highlightColor: MilkLinkColors.lightBlue.withValues(alpha: 0.5),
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
          minimumSize: const Size(64, 44),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
        ),
      ),
      cardTheme: CardThemeData(
        color: Colors.white,
        elevation: 1,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
      ),
      dividerTheme: DividerThemeData(color: MilkLinkColors.paleBlue.withValues(alpha: 0.9), space: 1),
    );
  }
}

/// Browser window size classes. The website adapts between desktop, laptop
/// and tablet widths; phones use the Android app.
enum WindowClass { compact, medium, expanded, large }

class Breakpoints {
  Breakpoints._();
  static const double medium = 600;
  static const double expanded = 1024;
  static const double large = 1440;

  static WindowClass of(double width) {
    if (width >= large) return WindowClass.large;
    if (width >= expanded) return WindowClass.expanded;
    if (width >= medium) return WindowClass.medium;
    return WindowClass.compact;
  }

  static WindowClass ofContext(BuildContext context) => of(MediaQuery.sizeOf(context).width);
}
