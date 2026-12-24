import 'package:flutter/material.dart' show Color, IconData, Icons;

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
  'Active', 'Approved', 'Verified', 'Eligible', 'Qualified', 'DonorQualified', 'PasteurizedForDispensing', 'Cleared', 'Passed', 'Completed', 'Received',
  'Synced', 'Published', 'Scheduled', 'Confirmed', 'Delivered', 'Done', 'InStock',
};
const _error = {
  'Deactivated', 'Rejected', 'Ineligible', 'Disqualified', 'PermanentlyDeferred', 'DonorDisqualified', 'Archived', 'Failed', 'Expired', 'Discarded', 'Cancelled', 'Canceled',
  'Sync failed', 'Needs review', 'NotAccepted',
};
const _info = {
  'UnderReview', 'Processing', 'PrePasteurizationTesting', 'Pasteurization', 'PostPasteurizationTesting', 'Cooling',
  'ForPreparation', 'ReadyForRelease', 'ForPickupOrDelivery', 'InProgress', 'Syncing',
  'Assigned', 'Collected', 'Reserved', 'RawForPasteurization', 'PasteurizedAwaitingCulture',
  'ScheduledForPasteurization', 'ProcessingMilkScreening',
};
const _neutral = {'Draft', 'Unverified', 'Inactive', 'Recorded', 'Dispensed', 'Depleted', 'Fully dispensed'};

/// Status strings come from shared/contracts/statuses.json; anything pending or unknown is the warning tone.
StatusTone statusTone(String status) {
  if (_success.contains(status)) return StatusTone.success;
  if (_error.contains(status)) return StatusTone.error;
  if (_info.contains(status)) return StatusTone.info;
  if (_neutral.contains(status)) return StatusTone.neutral;
  return StatusTone.warning;
}

/// Text and icon colour of a status. All blue shades: closed or failed
/// statuses use deep navy (with a cancel icon), not red.
Color toneColor(StatusTone tone) {
  switch (tone) {
    case StatusTone.success:
      return MilkLinkColors.success;
    case StatusTone.error:
      return MilkLinkColors.navy;
    case StatusTone.info:
      return MilkLinkColors.secondary;
    case StatusTone.neutral:
      return MilkLinkColors.muted;
    case StatusTone.warning:
      return MilkLinkColors.warning;
  }
}

/// Full badge style of a status. Shades alone are close, so each tone also
/// differs in fill (solid, tinted, outlined) and icon.
({Color background, Color foreground, Color? border, IconData icon}) toneStyle(StatusTone tone) {
  switch (tone) {
    case StatusTone.success:
      return (background: MilkLinkColors.success, foreground: const Color(0xFFFFFFFF), border: null, icon: Icons.check_circle);
    case StatusTone.error:
      return (background: MilkLinkColors.errorTint, foreground: MilkLinkColors.navy, border: MilkLinkColors.navy, icon: Icons.cancel_outlined);
    case StatusTone.info:
      return (background: MilkLinkColors.lightBlue, foreground: MilkLinkColors.primary, border: null, icon: Icons.autorenew);
    case StatusTone.neutral:
      return (background: MilkLinkColors.mutedTint, foreground: MilkLinkColors.muted, border: null, icon: Icons.remove_circle_outline);
    case StatusTone.warning:
      return (background: MilkLinkColors.background, foreground: MilkLinkColors.warning, border: MilkLinkColors.warning, icon: Icons.schedule);
  }
}

/// Display names that differ from the stored value. Donation collection
/// requests keep their stored statuses (Requested, Scheduled); donors and
/// staff see them as "Pending Pickup Request" and "Confirmed".
const _statusDisplay = {
  'Requested': 'Pending Pickup Request',
  'Scheduled': 'Confirmed',
  // Derived donation workflow stages (statuses.json donationStages).
  'DonorQualified': 'Donor Qualified',
  'DonorDeferred': 'Donor Deferred',
  'DonorDisqualified': 'Donor Disqualified',
  'PendingMilkCollection': 'Pending Milk Collection or Processing',
  'ProcessingMilkScreening': 'Processing / Milk Screening',
  // Milk storage stages (statuses.json milkStages).
  'RawAwaitingDonorScreening': 'Raw Milk Awaiting Donor Screening',
  'RawForPasteurization': 'Raw Milk for Pasteurization',
  'PasteurizedAwaitingCulture': 'Pasteurized Milk Awaiting Culturing Results',
  'PasteurizedForDispensing': 'Pasteurized Milk for Dispensing',
};

/// "ReadyForRelease" -> "Ready For Release"; labels already containing spaces are unchanged.
String statusLabel(String status) =>
    _statusDisplay[status] ??
    (status.contains(' ') ? status : status.replaceAllMapped(RegExp(r'(?<=[a-z])(?=[A-Z])'), (_) => ' '));
