import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import '../components/responsive_grid.dart';
import 'theme.dart';

/// Building blocks of the donor and recipient website. These pages continue
/// the public landing page: a photo banner, full-width sections with centred
/// content, rounded cards and a footer, instead of an admin workspace.

/// Content width of member pages, the same as the public site.
const double memberMaxWidth = 1180;

/// Marks a subtree as part of the donor/recipient website. Shared page
/// widgets (PortalPage, Panel, KpiCard, ContentCard) switch to the website
/// style inside it; staff and admin pages are unchanged.
class MemberSite extends InheritedWidget {
  const MemberSite({super.key, required super.child});

  static bool of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<MemberSite>() != null;

  @override
  bool updateShouldNotify(MemberSite oldWidget) => false;
}

/// Horizontal padding of member sections for the current window width.
double memberGutter(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  return w < Breakpoints.medium ? MilkLinkSpacing.md : (w < 1360 ? MilkLinkSpacing.xl : 64);
}

/// Buttons placed on a dark banner: white filled button, white outline.
ThemeData _onDark(ThemeData theme) => theme.copyWith(
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: Colors.white,
          foregroundColor: MilkLinkColors.heading,
          disabledBackgroundColor: Colors.white.withValues(alpha: 0.35),
          disabledForegroundColor: Colors.white70,
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w700),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white, width: 1.5),
          minimumSize: const Size(0, 52),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: const StadiumBorder(),
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(style: TextButton.styleFrom(foregroundColor: Colors.white)),
      iconButtonTheme: IconButtonThemeData(style: IconButton.styleFrom(foregroundColor: Colors.white)),
    );

/// Full-width photo banner with a navy-to-blue overlay, like the landing page hero.
class MemberHero extends StatelessWidget {
  const MemberHero({
    super.key,
    required this.title,
    this.eyebrow,
    this.subtitle,
    this.actions = const [],
    this.leading,
    this.badge,
    this.tall = false,
  });
  final String title;
  final String? eyebrow;
  final String? subtitle;
  final List<Widget> actions;

  /// Shown before the title, for example a back button.
  final Widget? leading;

  /// Shown after the title, for example a status badge.
  final Widget? badge;

  /// The home page banner is taller and uses a larger headline.
  final bool tall;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    final headline = (tall ? (compact ? theme.textTheme.headlineMedium : theme.textTheme.displaySmall) : theme.textTheme.headlineMedium)
        ?.copyWith(color: Colors.white, fontWeight: FontWeight.w800);
    return Container(
      decoration: BoxDecoration(
        image: DecorationImage(image: MilkLinkAssets.photo(), fit: BoxFit.cover, onError: (_, __) {}),
      ),
      child: Container(
        width: double.infinity,
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
            colors: [MilkLinkColors.heading.withValues(alpha: 0.94), MilkLinkColors.primary.withValues(alpha: 0.7)],
          ),
        ),
        padding: EdgeInsets.symmetric(
          horizontal: memberGutter(context),
          vertical: tall ? (compact ? 40 : 72) : (compact ? 28 : 44),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: memberMaxWidth),
            child: Theme(
              data: _onDark(theme),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (leading != null) ...[leading!, const SizedBox(width: 8)],
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    if (eyebrow != null) ...[
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                        decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(20)),
                        child: Text(eyebrow!, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(height: 14),
                    ],
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Wrap(spacing: 12, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                        Text(title, style: headline),
                        if (badge != null) badge!,
                      ]),
                    ),
                    if (subtitle != null) ...[
                      const SizedBox(height: 10),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 680),
                        child: Text(subtitle!, style: theme.textTheme.bodyLarge?.copyWith(color: Colors.white, fontSize: tall && !compact ? 18 : 16)),
                      ),
                    ],
                    if (actions.isNotEmpty) ...[
                      SizedBox(height: tall ? 28 : 20),
                      Wrap(spacing: 12, runSpacing: 12, children: actions),
                    ],
                  ]),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A full-width band with a centred column, an optional heading with the
/// landing page's accent underline, and an optional link on the right.
class MemberSection extends StatelessWidget {
  const MemberSection({super.key, this.title, this.subtitle, this.trailing, this.tinted = false, required this.child, this.top});
  final String? title;
  final String? subtitle;
  final Widget? trailing;
  final bool tinted;
  final Widget child;

  /// Overrides the top padding (used right under a banner).
  final double? top;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    final v = compact ? MilkLinkSpacing.xl : 56.0;
    return Container(
      width: double.infinity,
      color: tinted ? MilkLinkColors.paleBlue.withValues(alpha: 0.35) : Colors.white,
      padding: EdgeInsets.fromLTRB(memberGutter(context), top ?? v, memberGutter(context), v),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: memberMaxWidth),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (title != null) ...[
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 12,
                runSpacing: 8,
                children: [
                  Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                    Text(title!, style: theme.textTheme.headlineSmall?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700)),
                    Container(margin: const EdgeInsets.only(top: 8), width: 56, height: 4, color: MilkLinkColors.accent),
                    if (subtitle != null) ...[
                      const SizedBox(height: 10),
                      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 680), child: Text(subtitle!, style: theme.textTheme.bodyLarge)),
                    ],
                  ]),
                  if (trailing != null) trailing!,
                ],
              ),
              const SizedBox(height: MilkLinkSpacing.lg),
            ],
            child,
          ]),
        ),
      ),
    );
  }
}

/// Rounded white card with a soft shadow, used across member pages.
class MemberCard extends StatelessWidget {
  const MemberCard({super.key, required this.child, this.onTap, this.padding = const EdgeInsets.all(MilkLinkSpacing.lg), this.color});
  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsets padding;
  final Color? color;

  static BoxDecoration decoration([Color? color]) => BoxDecoration(
        color: color ?? Colors.white,
        borderRadius: BorderRadius.circular(MilkLinkRadii.xl),
        border: Border.all(color: MilkLinkColors.cardBorder),
        boxShadow: [BoxShadow(color: MilkLinkColors.shadow.withValues(alpha: 0.06), blurRadius: 18, offset: const Offset(0, 6))],
      );

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: decoration(color),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: BorderRadius.circular(MilkLinkRadii.xl),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: padding, child: child)),
      ),
    );
  }
}

/// Lays cards out in 1 to [maxColumns] equal columns depending on width.
class MemberGrid extends StatelessWidget {
  const MemberGrid({super.key, required this.children, this.minWidth = 300, this.maxColumns = 3, this.gap = 20});
  final List<Widget> children;
  final double minWidth;
  final int maxColumns;
  final double gap;

  @override
  Widget build(BuildContext context) {
    // A render-object grid, not LayoutBuilder, so it also works where a parent
    // measures intrinsic sizes (see responsive_grid.dart).
    return ResponsiveGrid(minItemWidth: minWidth, maxColumns: maxColumns, spacing: gap, runSpacing: gap, children: children);
  }
}

/// A placeholder picture for content without a cover image: brand gradient and an icon.
class MemberArtwork extends StatelessWidget {
  const MemberArtwork({super.key, required this.icon, this.height = 160});
  final IconData icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: height,
      width: double.infinity,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [MilkLinkColors.primary, MilkLinkColors.heading],
        ),
      ),
      child: Icon(icon, size: 56, color: Colors.white.withValues(alpha: 0.85)),
    );
  }
}

/// Footer height: one value per layout, never dependent on page content.
/// Phones stack the brand above the tagline, so they get a taller band.
/// Both include the copyright line at the bottom.
const double memberFooterHeight = 124;
const double memberFooterHeightCompact = 176;

/// Site footer for member pages. Always [memberFooterHeight] tall
/// ([memberFooterHeightCompact] on phones); text that does not fit is
/// shortened with an ellipsis instead of growing the band.
class MemberFooter extends StatelessWidget {
  const MemberFooter({super.key, this.links = const []});

  /// Optional small links shown with the tagline (the landing page's
  /// Privacy Notice and Terms). They fit inside the same fixed height.
  final List<(String, VoidCallback)> links;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final compact = Breakpoints.ofContext(context) == WindowClass.compact;
    final text = Text(
      'Every drop gives a newborn a stronger start.',
      maxLines: compact && links.isEmpty ? 2 : 1,
      overflow: TextOverflow.ellipsis,
      textAlign: compact ? TextAlign.center : TextAlign.end,
      style: theme.textTheme.bodyMedium?.copyWith(color: Colors.white70),
    );
    final linkStyle = theme.textTheme.bodySmall?.copyWith(color: Colors.white, decoration: TextDecoration.underline, decorationColor: Colors.white);
    final tagline = links.isEmpty
        ? text
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.end,
            children: [
              text,
              const SizedBox(height: 6),
              Row(mainAxisSize: MainAxisSize.min, children: [
                for (final (i, (label, onTap)) in links.indexed) ...[
                  if (i > 0) const SizedBox(width: 16),
                  InkWell(onTap: onTap, child: Text(label, maxLines: 1, style: linkStyle)),
                ],
              ]),
            ],
          );
    final brand = Row(mainAxisSize: MainAxisSize.min, children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(MilkLinkRadii.sm)),
        child: MilkLinkAssets.logo(height: 32),
      ),
      const SizedBox(width: 12),
      Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('MilkLink', style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
        Text('Pasig City Human Milk Bank', maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70)),
      ]),
    ]);
    return Container(
      width: double.infinity,
      height: compact ? memberFooterHeightCompact : memberFooterHeight,
      color: MilkLinkColors.heading,
      padding: EdgeInsets.symmetric(horizontal: memberGutter(context)),
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: memberMaxWidth),
        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
          if (compact) ...[brand, SizedBox(height: links.isEmpty ? 12 : 8), tagline]
          else Row(children: [brand, const SizedBox(width: 24), Expanded(child: tagline)]),
          const SizedBox(height: 10),
          const Divider(height: 1, color: Colors.white24),
          const SizedBox(height: 8),
          Text(
            '© ${DateTime.now().year} MilkLink. Personal data is handled under RA 10173, the Data Privacy Act of 2012.',
            maxLines: compact ? 2 : 1,
            overflow: TextOverflow.ellipsis,
            textAlign: compact ? TextAlign.center : TextAlign.start,
            style: theme.textTheme.bodySmall?.copyWith(color: Colors.white70),
          ),
        ]),
      ),
    );
  }
}

/// Scrolling layout for every member page: content, then [MemberFooter].
/// Short pages fill the viewport (min-height 100vh) and push the footer to
/// the bottom; long pages scroll and the footer follows the content. The
/// footer is part of the scroll, never fixed over content.
class MemberScrollPage extends StatelessWidget {
  const MemberScrollPage({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return CustomScrollView(slivers: [
      SliverList(delegate: SliverChildListDelegate(children)),
      // Takes the rest of the viewport when content is short (no blank band
      // under the footer), and only the footer's height when content is long.
      const SliverFillRemaining(
        hasScrollBody: false,
        child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [MemberFooter()]),
      ),
    ]);
  }
}
