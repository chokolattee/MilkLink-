import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

/// One record in a mobile list: title, status badge, a few icon lines, and an
/// optional action button. The whole card is one large touch target.
class RecordCard extends StatelessWidget {
  const RecordCard({
    super.key,
    required this.title,
    this.subtitle,
    this.status,
    this.lines = const [],
    this.onTap,
    this.onActions,
    this.leading,
  });
  final String title;
  final String? subtitle;
  final String? status;

  /// Icon and text pairs, e.g. (Icons.event, '12 Mar 2026').
  final List<(IconData, String)> lines;
  final VoidCallback? onTap;

  /// Opens the record's action sheet. Shows a "more" button when set.
  final VoidCallback? onActions;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 72),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 12, 4, 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (leading != null) ...[leading!, const SizedBox(width: 12)],
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Expanded(child: Text(title, style: theme.textTheme.titleSmall)),
                    if (status != null) ...[const SizedBox(width: 8), StatusBadge(status!)],
                  ]),
                  if (subtitle != null) Text(subtitle!, style: theme.textTheme.bodySmall),
                  for (final (icon, text) in lines)
                    if (text.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Row(children: [
                          Icon(icon, size: 16, color: MilkLinkColors.text.withValues(alpha: 0.6)),
                          const SizedBox(width: 6),
                          Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
                        ]),
                      ),
                ]),
              ),
              if (onActions != null)
                IconButton(tooltip: 'Actions', icon: const Icon(Icons.more_vert), onPressed: onActions)
              else if (onTap != null)
                const Padding(padding: EdgeInsets.only(top: 12, right: 8), child: Icon(Icons.chevron_right)),
            ]),
          ),
        ),
      ),
    );
  }
}

/// A highlighted card for the home screen: where a record stands and what to do next.
class StatusCard extends StatelessWidget {
  const StatusCard({super.key, required this.title, required this.message, this.status, this.tone, this.icon, this.action, this.onAction});
  final String title;
  final String message;

  /// Status value; also sets the colour when [tone] is not given.
  final String? status;
  final StatusTone? tone;
  final IconData? icon;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = toneColor(tone ?? (status == null ? StatusTone.info : statusTone(status!)));
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 5))),
        padding: const EdgeInsets.all(MilkLinkSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(icon ?? Icons.info_outline, color: color),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            if (status != null) StatusBadge(status!),
          ]),
          const SizedBox(height: 8),
          Text(message),
          if (action != null && onAction != null) ...[
            const SizedBox(height: 12),
            FilledButton(style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(minTouchTarget)), onPressed: onAction, child: Text(action!)),
          ],
        ]),
      ),
    );
  }
}

/// Small figure tile for compact home KPIs (two per row on a phone).
class FigureTile extends StatelessWidget {
  const FigureTile({super.key, required this.label, required this.value, required this.icon, this.onTap});
  final String label;
  final String value;
  final IconData icon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, color: MilkLinkColors.primary),
            const SizedBox(height: 6),
            // Large figures (e.g. "12,345 mL") shrink instead of overflowing a narrow tile.
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(value, style: theme.textTheme.headlineSmall, maxLines: 1)),
            Text(label, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          ]),
        ),
      ),
    );
  }
}

/// Two-column grid of [FigureTile]s.
class FigureGrid extends StatelessWidget {
  const FigureGrid({super.key, required this.tiles});
  final List<Widget> tiles;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      child: LayoutBuilder(builder: (context, c) {
        const gap = 12.0;
        // No width limit (e.g. inside a Row): stack at natural width.
        if (!c.hasBoundedWidth) return Column(mainAxisSize: MainAxisSize.min, children: tiles);
        final cols = c.maxWidth >= 560 ? 3 : 2;
        final w = (c.maxWidth - gap * (cols - 1)) / cols;
        return Wrap(spacing: gap, runSpacing: gap, children: [for (final t in tiles) SizedBox(width: w, child: t)]);
      }),
    );
  }
}

/// Vertical progress timeline built from shared [TimelineStep]s (for example
/// [requestTimeline]). Reached steps show their date; the current one is bold.
class ProgressTimeline extends StatelessWidget {
  const ProgressTimeline(this.steps, {super.key});
  final List<TimelineStep> steps;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Color colorOf(TimelineStep s) => s.failed
        ? MilkLinkColors.error
        : s.done
            ? MilkLinkColors.success
            : s.current
                ? MilkLinkColors.primary
                : MilkLinkColors.text.withValues(alpha: 0.35);
    return Column(children: [
      for (var i = 0; i < steps.length; i++)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 32,
              child: Column(children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: steps[i].done || steps[i].failed ? colorOf(steps[i]) : Colors.white,
                    border: Border.all(color: colorOf(steps[i]), width: 2),
                  ),
                  child: Icon(
                    steps[i].failed ? Icons.close : (steps[i].done ? Icons.check : null),
                    size: 14,
                    color: Colors.white,
                  ),
                ),
                if (i < steps.length - 1)
                  Expanded(child: Container(width: 2, color: steps[i].done ? MilkLinkColors.success : MilkLinkColors.paleBlue)),
              ]),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Semantics(
                  label: '${steps[i].label}, ${steps[i].failed ? 'stopped' : steps[i].done ? 'done' : steps[i].current ? 'current step' : 'not reached'}',
                  excludeSemantics: false,
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(steps[i].label,
                        style: steps[i].current || steps[i].failed
                            ? theme.textTheme.titleSmall?.copyWith(color: colorOf(steps[i]))
                            : theme.textTheme.bodyMedium),
                    if (steps[i].at != null) Text(formatDateTime(steps[i].at), style: theme.textTheme.bodySmall),
                    if (steps[i].note != null && steps[i].note!.isNotEmpty) Text(steps[i].note!, style: theme.textTheme.bodySmall),
                  ]),
                ),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// Titled section inside a mobile detail screen.
class SectionCard extends StatelessWidget {
  const SectionCard({super.key, required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(MilkLinkSpacing.md),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)), if (trailing != null) trailing!]),
          const SizedBox(height: 12),
          child,
        ]),
      ),
    );
  }
}

/// Label above value rows for a detail screen (one column on a phone).
class FactList extends StatelessWidget {
  const FactList(this.facts, {super.key});
  final List<(String, String?)> facts;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (label, value) in facts)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(label, style: theme.textTheme.bodySmall),
            Text(value == null || value.isEmpty ? '—' : value, style: theme.textTheme.bodyLarge),
          ]),
        ),
    ]);
  }
}
