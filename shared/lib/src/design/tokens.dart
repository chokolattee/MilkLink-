import 'package:flutter/material.dart';

import '../theme/milklink_colors.dart';

/// Spacing scale shared by mobile and website (logical pixels).
class MilkLinkSpacing {
  MilkLinkSpacing._();
  static const double xs = 4;
  static const double sm = 8;
  static const double md = 16;
  static const double lg = 24;
  static const double xl = 32;
  static const double xxl = 48;
}

class MilkLinkRadii {
  MilkLinkRadii._();
  static const double sm = 6;
  static const double md = 8;
  static const double lg = 12;
  static const double xl = 20;
}

/// Minimum touch target (Material guidance): 48 x 48 logical pixels.
const double minTouchTarget = 48;

/// Window size classes. Both apps use the same breakpoints; each decides its own layout per class.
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

/// Meaning of a status, used for its colour on both platforms.
enum StatusTone { success, warning, error, info, neutral }

const _success = {
  'Active', 'Approved', 'Verified', 'Eligible', 'Cleared', 'Passed', 'Completed', 'Released', 'Received',
  'Synced', 'Published', 'Scheduled', 'Confirmed', 'Delivered',
};
const _error = {
  'Deactivated', 'Rejected', 'Ineligible', 'Archived', 'Failed', 'Quarantine', 'Expired', 'Disposed', 'Cancelled',
  'Sync failed', 'Needs review',
};
const _info = {
  'UnderReview', 'Processing', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling',
  'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery', 'InProgress', 'Syncing', 'AwaitingPasteurization',
  'PasteurizedStorage',
};
const _neutral = {'Draft', 'Unverified', 'Inactive', 'Recorded'};

/// Status strings come from shared/contracts/statuses.json; anything pending or unknown is amber.
StatusTone statusTone(String status) {
  if (_success.contains(status)) return StatusTone.success;
  if (_error.contains(status)) return StatusTone.error;
  if (_info.contains(status)) return StatusTone.info;
  if (_neutral.contains(status)) return StatusTone.neutral;
  return StatusTone.warning;
}

Color toneColor(StatusTone tone) {
  switch (tone) {
    case StatusTone.success:
      return MilkLinkColors.success;
    case StatusTone.error:
      return MilkLinkColors.error;
    case StatusTone.info:
      return MilkLinkColors.secondary;
    case StatusTone.neutral:
      return MilkLinkColors.text;
    case StatusTone.warning:
      return MilkLinkColors.warning;
  }
}

/// "ReadyForRelease" -> "Ready For Release"; labels already containing spaces are unchanged.
String statusLabel(String status) =>
    status.contains(' ') ? status : status.replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' ');
