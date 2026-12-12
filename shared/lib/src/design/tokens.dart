import 'dart:ui' show Color;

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

// Screen-size breakpoints are not shared: each app defines its own layout rules.

/// Meaning of a status, used for its colour on both platforms.
enum StatusTone { success, warning, error, info, neutral }

const _success = {
  'Active', 'Approved', 'Verified', 'Eligible', 'Cleared', 'Passed', 'Completed', 'Released', 'Received',
  'Synced', 'Published', 'Scheduled', 'Confirmed', 'Delivered', 'Done',
};
const _error = {
  'Deactivated', 'Rejected', 'Ineligible', 'Archived', 'Failed', 'Quarantine', 'Expired', 'Disposed', 'Cancelled', 'Canceled',
  'Sync failed', 'Needs review',
};
const _info = {
  'UnderReview', 'Processing', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling',
  'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery', 'InProgress', 'Syncing', 'AwaitingPasteurization',
  'PasteurizedStorage', 'Assigned', 'Collected', 'Reserved',
};
const _neutral = {'Draft', 'Unverified', 'Inactive', 'Recorded', 'Dispensed'};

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

/// Display names that differ from the stored value. Donation collection
/// requests keep their stored statuses (Requested, Scheduled); donors and
/// staff see them as "Pending Confirmation" and "Confirmed".
const _statusDisplay = {
  'Requested': 'Pending Confirmation',
  'Scheduled': 'Confirmed',
};

/// "ReadyForRelease" -> "Ready For Release"; labels already containing spaces are unchanged.
String statusLabel(String status) =>
    _statusDisplay[status] ??
    (status.contains(' ') ? status : status.replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' '));
