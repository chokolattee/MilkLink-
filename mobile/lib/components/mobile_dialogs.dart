import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Confirmation as a bottom sheet with full-width buttons (easy to reach with a
/// thumb). Returns true only when confirmed.
Future<bool> showConfirmSheet(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  bool destructive = false,
}) async {
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 0, MilkLinkSpacing.md, MilkLinkSpacing.md),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: Theme.of(ctx).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text(message),
          const SizedBox(height: MilkLinkSpacing.md),
          FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size.fromHeight(minTouchTarget),
              backgroundColor: destructive ? MilkLinkColors.error : null,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(confirm),
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
        ]),
      ),
    ),
  );
  return ok == true;
}

/// Confirmation that needs a written reason (reject, cancel, mark missed...).
/// The sheet rises above the keyboard. Returns the trimmed reason, or null when cancelled.
Future<String?> showReasonSheet(
  BuildContext context, {
  required String title,
  String? message,
  required String confirm,
  String label = 'Reason',
  bool required = true,
  bool destructive = false,
}) {
  final ctrl = TextEditingController();
  final form = GlobalKey<FormState>();
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 0, MilkLinkSpacing.md, MilkLinkSpacing.md),
          child: Form(
            key: form,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(title, style: Theme.of(ctx).textTheme.titleLarge),
              if (message != null) ...[const SizedBox(height: 8), Text(message)],
              const SizedBox(height: MilkLinkSpacing.md),
              TextFormField(
                controller: ctrl,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                maxLength: 1000,
                decoration: InputDecoration(labelText: required ? label : '$label (optional)'),
                validator: (v) => required && (v ?? '').trim().isEmpty ? 'Enter a reason' : null,
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(minTouchTarget),
                  backgroundColor: destructive ? MilkLinkColors.error : null,
                ),
                onPressed: () {
                  if (!form.currentState!.validate()) return;
                  Navigator.pop(ctx, ctrl.text.trim());
                },
                child: Text(confirm),
              ),
              const SizedBox(height: 8),
              OutlinedButton(
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)),
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel'),
              ),
            ]),
          ),
        ),
      ),
    ),
  );
}

/// One action in an [showActionSheet].
class SheetAction<T> {
  const SheetAction(this.value, this.label, this.icon, {this.destructive = false, this.enabled = true, this.hint});
  final T value;
  final String label;
  final IconData icon;
  final bool destructive;
  final bool enabled;

  /// Why the action is disabled, or a short explanation.
  final String? hint;
}

/// Bottom sheet listing the actions allowed on a record. Returns the chosen value.
Future<T?> showActionSheet<T>(BuildContext context, {String? title, required List<SheetAction<T>> actions}) {
  return showModalBottomSheet<T>(
    context: context,
    showDragHandle: true,
    // Scroll-controlled + scrollable: many actions on a landscape phone
    // would otherwise overflow the default half-height sheet.
    isScrollControlled: true,
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 0, MilkLinkSpacing.md, 8),
            child: Text(title, style: Theme.of(ctx).textTheme.titleMedium),
          ),
        if (actions.isEmpty)
          const Padding(padding: EdgeInsets.all(MilkLinkSpacing.md), child: Text('No actions are available for this record.')),
        for (final a in actions)
          ListTile(
            enabled: a.enabled,
            minTileHeight: minTouchTarget,
            leading: Icon(a.icon, color: a.destructive && a.enabled ? MilkLinkColors.error : null),
            title: Text(a.label, style: a.destructive && a.enabled ? const TextStyle(color: MilkLinkColors.error) : null),
            subtitle: a.hint == null ? null : Text(a.hint!),
            onTap: () => Navigator.pop(ctx, a.value),
          ),
        const SizedBox(height: 8),
      ]),
      ),
    ),
  );
}
