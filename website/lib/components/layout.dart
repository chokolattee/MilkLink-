import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import 'responsive_grid.dart';

/// Standard website page: title, optional subtitle and actions, then content.
class PortalPage extends StatelessWidget {
  const PortalPage({super.key, required this.title, this.subtitle, this.actions = const [], required this.children});
  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    // Donor and recipient website: photo banner, a full-width section, footer.
    if (MemberSite.of(context)) {
      return ListView(padding: EdgeInsets.zero, children: [
        MemberHero(title: title, subtitle: subtitle, actions: actions),
        MemberSection(
          top: MilkLinkSpacing.xl,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
        const MemberFooter(),
      ]);
    }
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    final pad = compact ? MilkLinkSpacing.md : MilkLinkSpacing.lg;
    // Extra bottom room so the floating assistant button never covers the
    // last row or a table's pagination controls.
    return ListView(padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 80), children: [
      Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        runSpacing: 12,
        spacing: 12,
        children: [
          Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
            Text(title, style: Theme.of(context).textTheme.headlineSmall),
            if (subtitle != null) Text(subtitle!, style: Theme.of(context).textTheme.bodyMedium),
          ]),
          if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
        ],
      ),
      SizedBox(height: pad),
      ...children,
    ]);
  }
}

/// A titled white panel used inside pages and detail workspaces.
class Panel extends StatelessWidget {
  const Panel({super.key, this.title, this.trailing, required this.child, this.padding = const EdgeInsets.all(MilkLinkSpacing.md)});
  final String? title;
  final Widget? trailing;
  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    final member = MemberSite.of(context);
    final body = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (title != null) ...[
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(title!,
                style: member
                    ? Theme.of(context).textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)
                    : Theme.of(context).textTheme.titleMedium),
            if (trailing != null) trailing!,
          ],
        ),
        SizedBox(height: member ? 16 : 12),
      ],
      child,
    ]);
    // Member website: rounded card with a soft shadow and roomier padding.
    if (member) {
      return MemberCard(padding: padding == const EdgeInsets.all(MilkLinkSpacing.md) ? const EdgeInsets.all(MilkLinkSpacing.lg) : padding, child: body);
    }
    return Card(margin: EdgeInsets.zero, child: Padding(padding: padding, child: body));
  }
}

/// Label and value pairs laid out in columns (two or three on wide screens).
class FieldList extends StatelessWidget {
  const FieldList(this.fields, {super.key, this.minColumnWidth = 240});
  final List<(String, String?)> fields;
  final double minColumnWidth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // ResponsiveGrid, not LayoutBuilder: FieldList is often placed in dialogs,
    // which measure intrinsic sizes (see responsive_grid.dart).
    return ResponsiveGrid(
      minItemWidth: minColumnWidth,
      maxColumns: 3,
      spacing: 16,
      runSpacing: 12,
      children: [for (final f in fields) _field(theme, f)],
    );
  }

  Widget _field(ThemeData theme, (String, String?) f) {
    final (label, value) = f;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
      Text(label, style: theme.textTheme.bodySmall),
      const SizedBox(height: 2),
      SelectableText(value == null || value.isEmpty ? '—' : value, style: theme.textTheme.bodyLarge),
    ]);
  }
}

/// Record detail layout: header with status and actions, a main column, and
/// side panels. Side panels move below the main column when space is short.
class DetailWorkspace extends StatelessWidget {
  const DetailWorkspace({
    super.key,
    required this.title,
    this.subtitle,
    this.status,
    this.actions = const [],
    required this.main,
    this.side = const [],
    this.onBack,
  });
  final String title;
  final String? subtitle;
  final String? status;
  final List<Widget> actions;
  final List<Widget> main;
  final List<Widget> side;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final wide = Breakpoints.ofContext(context).index >= WindowClass.expanded.index;
    final pad = wide ? MilkLinkSpacing.lg : MilkLinkSpacing.md;
    Widget column(List<Widget> items) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < items.length; i++) ...[if (i > 0) const SizedBox(height: MilkLinkSpacing.md), items[i]],
        ]);
    // Member website: the record's title, status and actions sit in the banner.
    if (MemberSite.of(context)) {
      return ListView(padding: EdgeInsets.zero, children: [
        MemberHero(
          title: title,
          subtitle: subtitle,
          actions: actions,
          badge: status == null ? null : StatusBadge(status!),
          leading: onBack == null ? null : IconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Icons.arrow_back)),
        ),
        MemberSection(
          top: MilkLinkSpacing.xl,
          child: wide && side.isNotEmpty
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(flex: 2, child: column(main)),
                  const SizedBox(width: MilkLinkSpacing.lg),
                  Expanded(child: column(side)),
                ])
              : column([...main, ...side]),
        ),
        const MemberFooter(),
      ]);
    }
    final header = Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 12,
      runSpacing: 12,
      children: [
        Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (onBack != null) IconButton(tooltip: 'Back', onPressed: onBack, icon: const Icon(Icons.arrow_back)),
          // Flexible + Wrap so long titles wrap instead of overflowing on narrow screens.
          Flexible(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
              Wrap(spacing: 12, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                Text(title, style: Theme.of(context).textTheme.headlineSmall),
                if (status != null) StatusBadge(status!),
              ]),
              if (subtitle != null) Text(subtitle!),
            ]),
          ),
        ]),
        if (actions.isNotEmpty) Wrap(spacing: 8, runSpacing: 8, children: actions),
      ],
    );
    // Staff portal: the sidebar already takes up to 272 px, so decide the
    // two-column split from the width actually available (tablets and small
    // laptops get stacked panels instead of a ~230 px side column).
    return LayoutBuilder(builder: (context, c) {
      final split = side.isNotEmpty && c.maxWidth >= 900;
      return ListView(padding: EdgeInsets.fromLTRB(pad, pad, pad, pad + 80), children: [
      header,
      SizedBox(height: pad),
      if (split)
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 2, child: column(main)),
          const SizedBox(width: MilkLinkSpacing.lg),
          Expanded(child: column(side)),
        ])
      else
        column([...main, ...side]),
    ]);
    });
  }
}

/// Multi-column form layout. Each field takes [span] of the available columns.
class FormGrid extends StatelessWidget {
  const FormGrid({super.key, required this.children, this.maxColumns = 3, this.minFieldWidth = 260});
  final List<FormSpan> children;
  final int maxColumns;
  final double minFieldWidth;

  @override
  Widget build(BuildContext context) {
    // ResponsiveGrid, not LayoutBuilder: forms sit in dialogs, which measure
    // intrinsic sizes (see responsive_grid.dart).
    return ResponsiveGrid(
      minItemWidth: minFieldWidth,
      maxColumns: maxColumns,
      spans: [for (final f in children) f.span],
      children: [for (final f in children) f.child],
    );
  }
}

class FormSpan {
  const FormSpan(this.child, {this.span = 1});
  final Widget child;
  final int span;
}

/// One headline number on a dashboard.
class KpiCard extends StatelessWidget {
  const KpiCard({super.key, required this.label, required this.value, required this.icon, this.tone = StatusTone.info, this.onTap, this.caption});
  final String label;
  final String value;
  final IconData icon;
  final StatusTone tone;
  final VoidCallback? onTap;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final color = toneColor(tone);
    final theme = Theme.of(context);
    // Member website: an open summary tile with a round icon and a large figure.
    if (MemberSite.of(context)) {
      return MemberCard(
        onTap: onTap,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          CircleAvatar(radius: 24, backgroundColor: color.withValues(alpha: 0.12), child: Icon(icon, color: color)),
          const SizedBox(height: 14),
          Text(value, style: theme.textTheme.headlineMedium?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(label, style: theme.textTheme.titleSmall, maxLines: 2, overflow: TextOverflow.ellipsis),
          if (caption != null) Text(caption!, style: theme.textTheme.bodySmall),
        ]),
      );
    }
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(MilkLinkSpacing.md),
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(MilkLinkRadii.md)),
              child: Icon(icon, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(value, style: theme.textTheme.headlineSmall),
                Text(label, style: theme.textTheme.bodyMedium, maxLines: 2, overflow: TextOverflow.ellipsis),
                if (caption != null) Text(caption!, style: theme.textTheme.bodySmall),
              ]),
            ),
            if (onTap != null) const Icon(Icons.chevron_right),
          ]),
        ),
      ),
    );
  }
}

/// Responsive grid of [KpiCard]s: 1 to 4 per row depending on width.
class KpiGrid extends StatelessWidget {
  const KpiGrid({super.key, required this.cards, this.minCardWidth = 240});
  final List<Widget> cards;
  final double minCardWidth;

  @override
  Widget build(BuildContext context) {
    return ResponsiveGrid(minItemWidth: minCardWidth, maxColumns: 4, children: cards);
  }
}

/// Horizontal bar comparison for real totals, e.g. requested vs approved vs dispensed.
/// Values are shown as numbers beside the bars, so the chart never stands alone.
class BarCompare extends StatelessWidget {
  const BarCompare({super.key, required this.bars, this.unit = ''});
  final List<(String, num, Color)> bars;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final maxV = bars.fold<num>(0, (m, b) => b.$2 > m ? b.$2 : m);
    return Column(children: [
      for (final (label, value, color) in bars)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Row(children: [
            SizedBox(width: 120, child: Text(label)),
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: maxV == 0 ? 0 : value / maxV,
                  minHeight: 14,
                  color: color,
                  backgroundColor: MilkLinkColors.paleBlue,
                  // Newer Flutter only accepts a number for a progress bar's
                  // semantics value, so the amount goes in the label.
                  semanticsLabel: '$label: $value$unit',
                ),
              ),
            ),
            SizedBox(width: 110, child: Text('$value$unit', textAlign: TextAlign.right)),
          ]),
        ),
    ]);
  }
}

/// Desktop dialog with a fixed comfortable width and an optional required reason.
Future<String?> showDecisionDialog(
  BuildContext context, {
  required String title,
  required String message,
  required String confirm,
  bool requireReason = false,
  String reasonLabel = 'Reason',
  bool destructive = false,
}) {
  final reason = TextEditingController();
  final form = GlobalKey<FormState>();
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      // Up to 520 px wide, never wider than the screen; scrolls when content is long.
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SizedBox(
          width: double.maxFinite,
          child: SingleChildScrollView(
            child: Form(
          key: form,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(message),
            if (requireReason) ...[
              const SizedBox(height: 16),
              TextFormField(
                controller: reason,
                autofocus: true,
                minLines: 2,
                maxLines: 5,
                maxLength: 1000,
                decoration: InputDecoration(labelText: reasonLabel),
                validator: (v) => (v ?? '').trim().isEmpty ? 'Enter a reason' : null,
              ),
            ],
          ]),
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          style: destructive ? FilledButton.styleFrom(backgroundColor: MilkLinkColors.error) : null,
          onPressed: () {
            if (requireReason && !form.currentState!.validate()) return;
            Navigator.pop(ctx, reason.text.trim());
          },
          child: Text(confirm),
        ),
      ],
    ),
  );
}
