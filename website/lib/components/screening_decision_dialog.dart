import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Donor screening decision: Pending, Qualified, Temporarily Deferred,
/// Permanently Deferred or Disqualified. Remarks are required for deferral and
/// disqualification. The server also checks the recorded blood screening and
/// the postpartum period before accepting Qualified.
/// Returns the PATCH /donors/:id/eligibility body, or null when cancelled.
class ScreeningDecisionDialog extends StatefulWidget {
  const ScreeningDecisionDialog({super.key, this.current, this.postpartum});
  final String? current;
  final dynamic postpartum;

  @override
  State<ScreeningDecisionDialog> createState() => _ScreeningDecisionDialogState();
}

class _ScreeningDecisionDialogState extends State<ScreeningDecisionDialog> {
  late String _status = donorScreeningStatuses.contains(widget.current) && widget.current != 'Pending' ? widget.current! : 'Qualified';
  final _notes = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final error = screeningDecisionError(_status, _notes.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    Navigator.pop(context, {'eligibilityStatus': _status, if (_notes.text.trim().isNotEmpty) 'notes': _notes.text.trim()});
  }

  @override
  Widget build(BuildContext context) {
    final required = screeningRemarksRequired.contains(_status);
    final p = widget.postpartum == null ? null : postpartumSummary(widget.postpartum);
    return AlertDialog(
      scrollable: true,
      title: const Text('Donor screening decision'),
      content: SizedBox(
        width: 560,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (p != null) ...[
            Row(children: [
              Icon(p.eligible ? Icons.check_circle_outline : Icons.error_outline, size: 18),
              const SizedBox(width: 8),
              Expanded(child: Text('Postpartum eligibility: ${p.text}')),
            ]),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final s in donorScreeningStatuses)
              ChoiceChip(
                label: Text(statusLabel(s)),
                selected: _status == s,
                onSelected: (_) => setState(() {
                  _status = s;
                  _error = null;
                }),
              ),
          ]),
          const SizedBox(height: 12),
          TextField(
            controller: _notes,
            maxLines: 3,
            maxLength: 2000,
            onChanged: (_) => setState(() => _error = null),
            decoration: InputDecoration(
              labelText: required ? 'Remarks / reason *' : 'Remarks (optional)',
              errorText: _error,
            ),
          ),
          const Text("Record the decision made under the milk bank's approved screening protocol.", style: TextStyle(fontSize: 12)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: _save, child: const Text('Save decision')),
      ],
    );
  }
}
