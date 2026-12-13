import 'package:flutter/material.dart';

/// Keep in sync with shared/contracts/theme.json.
///
/// All-blue palette. Statuses are told apart by blue shade, fill style and an
/// icon (see toneStyle in design/tokens.dart), never by colour alone. Red is
/// kept only for [error]: form validation, error messages and destructive
/// actions, where it is the expected accessibility signal.
class MilkLinkColors {
  MilkLinkColors._();

  static const navy = Color(0xFF0A1F44); // Deep Navy: navigation, headings, dark surfaces
  static const primary = Color(0xFF1D4ED8); // Royal Blue: primary buttons, active nav, links
  static const secondary = Color(0xFF3B82F6); // Medium Blue: secondary actions, info
  static const lightBlue = Color(0xFFDBEAFE); // Light Blue: card tints, selected states
  static const paleBlue = Color(0xFFEFF6FF); // Pale Blue: page backgrounds, inputs, hover
  static const background = Color(0xFFFFFFFF); // White: content surfaces
  static const heading = navy;
  static const text = Color(0xFF334155); // Slate text, readable on white and pale blue
  static const border = Color(0xFFCBD5E1);
  static const cardBorder = Color(0xFFE3EAF4); // Soft blue-gray: card outlines, header dividers
  static const shadow = Color(0xFF0B2545); // Navy shadow base; always used with low alpha
  static const mascotHighlight = Color(0xFFEAF3FF); // Mascot body gradient end (white to this)

  /// Highlight blue (was orange). Dark enough for small text on white (contrast > 5:1).
  static const accent = Color(0xFF0369A1);

  /// Status shades. Each pairs with its own icon and fill style.
  static const success = Color(0xFF1E3A8A); // Indigo-navy: done, approved, active
  static const warning = Color(0xFF2563EB); // Bright blue: pending, needs attention
  static const muted = Color(0xFF64748B); // Slate blue-gray: draft, inactive

  /// Status badge fills (see toneStyle in design/tokens.dart).
  static const errorTint = Color(0xFFE2E8F0); // Slate gray: rejected/failed badge fill (navy text, navy outline)
  static const mutedTint = Color(0xFFF1F5F9); // Light slate: draft/inactive badge fill (muted text)
  static const error = Color(0xFFC62828); // Red: validation, errors, destructive actions only
}
