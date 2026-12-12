import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import 'mobile_records.dart';

/// Phone widgets for the donor and recipient home screens.

/// Navy welcome header with one headline figure.
class PortalHeader extends StatelessWidget {
  const PortalHeader({super.key, required this.greeting, required this.caption, required this.figure, required this.figureLabel});
  final String greeting;
  final String caption;
  final String figure;
  final String figureLabel;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 6, MilkLinkSpacing.md, 6),
      padding: const EdgeInsets.all(MilkLinkSpacing.md),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(MilkLinkRadii.lg),
        gradient: const LinearGradient(colors: [MilkLinkColors.heading, MilkLinkColors.primary], begin: Alignment.topLeft, end: Alignment.bottomRight),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(greeting, style: t.titleLarge?.copyWith(color: Colors.white, fontWeight: FontWeight.w600)),
        Text(caption, style: t.bodySmall?.copyWith(color: Colors.white70)),
        const SizedBox(height: 14),
        Text(figure, style: t.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
        Text(figureLabel, style: t.bodyMedium?.copyWith(color: Colors.white70)),
      ]),
    );
  }
}

class QuickAction {
  const QuickAction(this.label, this.icon, this.path, {this.primary = false});
  final String label;
  final IconData icon;
  final String path;
  final bool primary;
}

/// Large square shortcuts, three per row, at least 48 dp tall.
class QuickActionGrid extends StatelessWidget {
  const QuickActionGrid({super.key, required this.actions});
  final List<QuickAction> actions;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      child: LayoutBuilder(builder: (context, c) {
        const gap = 10.0;
        // Three per row when there is a width limit; otherwise a natural tile width.
        final w = c.hasBoundedWidth ? ((c.maxWidth - gap * 2) / 3).clamp(0.0, double.infinity) : 120.0;
        return Wrap(spacing: gap, runSpacing: gap, children: [
          for (final a in actions)
            SizedBox(
              width: w,
              height: 88,
              child: Material(
                color: a.primary ? MilkLinkColors.primary : Colors.white,
                borderRadius: BorderRadius.circular(MilkLinkRadii.md),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => milkLinkGo(context, a.path),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Icon(a.icon, color: a.primary ? Colors.white : MilkLinkColors.primary),
                      const SizedBox(height: 6),
                      Text(a.label,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: a.primary ? Colors.white : MilkLinkColors.heading)),
                    ]),
                  ),
                ),
              ),
            ),
        ]);
      }),
    );
  }
}

/// A few content items (events, announcements or articles) linking to their reader page.
class NewsSection extends StatelessWidget {
  const NewsSection({super.key, required this.title, required this.items, required this.type});
  final String title;
  final List<Map<String, dynamic>> items;

  /// announcements, articles or events.
  final String type;

  String get _path => switch (type) { 'events' => Modules.events.path, 'articles' => Modules.articles.path, _ => Modules.announcements.path };
  IconData get _icon => switch (type) { 'events' => Icons.event_outlined, 'articles' => Icons.menu_book_outlined, _ => Icons.campaign_outlined };

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md, vertical: 6),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, 8, 8, 8),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text(title, style: Theme.of(context).textTheme.titleMedium)),
            TextButton(onPressed: () => milkLinkGo(context, _path), child: const Text('See all')),
          ]),
          if (items.isEmpty)
            const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Nothing published right now.'))
          else
            for (final x in items)
              ListTile(
                contentPadding: EdgeInsets.zero,
                minTileHeight: 56,
                leading: Icon(_icon, color: MilkLinkColors.primary),
                title: Text('${x['title']}', maxLines: 2, overflow: TextOverflow.ellipsis),
                subtitle: Text(type == 'events'
                    ? [day(x['date']), if (x['time'] != null) '${x['time']}', if (x['venue'] != null) '${x['venue']}'].join(' · ')
                    : day(x['publicationDate'])),
                trailing: type != 'events' && isNewContent(x) ? const StatusBadge('New') : const Icon(Icons.chevron_right),
                onTap: () => milkLinkGo(context, '$_path?id=${x['_id']}'),
              ),
        ]),
      ),
    );
  }
}
