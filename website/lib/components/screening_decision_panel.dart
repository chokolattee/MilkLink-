import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import 'layout.dart';
import 'records.dart';

/// Postpartum eligibility and the donor screening decision (status, remarks,
/// assigned personnel, assessment date), from GET /donors/:id or /donors/me.
class ScreeningDecisionPanel extends StatelessWidget {
  const ScreeningDecisionPanel({super.key, required this.donor, this.trailing});
  final Map<String, dynamic> donor;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final decision = mapOf(donor['screeningDecision']);
    final p = postpartumSummary(donor['postpartumEligibility']);
    final blood = mapOf(donor['bloodScreening']);
    final status = '${decision['status'] ?? donor['eligibilityStatus'] ?? 'Pending'}';
    return Panel(
      title: 'Screening decision',
      trailing: trailing,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (!p.eligible)
          InfoBanner('Postpartum eligibility: ${p.text}', icon: Icons.error_outline, color: MilkLinkColors.warning),
        FieldList([
          ('Decision', statusLabel(status)),
          ('Progress', donor['stage'] == null ? null : statusLabel('${donor['stage']}')),
          ('Postpartum eligibility', p.text),
          ('Blood screening', blood['recorded'] == true ? '${blood['count']} result(s) recorded' : 'Not recorded yet'),
          ('Remarks', '${decision['remarks'] ?? ''}'.isEmpty ? '—' : '${decision['remarks']}'),
          ('Assessed by', mapOf(decision['decidedBy'])['fullName']?.toString() ?? '—'),
          ('Assessment date', decision['decidedAt'] == null ? '—' : when(decision['decidedAt'])),
        ], minColumnWidth: 180),
      ]),
    );
  }
}
