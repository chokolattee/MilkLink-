import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

/// Tabs inside a scrolling page. Unlike TabBarView it needs no fixed height:
/// only the selected section is built, at its natural height.
class SectionTabs extends StatefulWidget {
  const SectionTabs({super.key, required this.tabs});
  final List<(String, Widget Function())> tabs;

  @override
  State<SectionTabs> createState() => _SectionTabsState();
}

class _SectionTabsState extends State<SectionTabs> with SingleTickerProviderStateMixin {
  late final TabController _c = TabController(length: widget.tabs.length, vsync: this)..addListener(() => setState(() {}));

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Material(
          color: MilkLinkColors.paleBlue.withValues(alpha: 0.5),
          child: TabBar(
            controller: _c,
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final (label, _) in widget.tabs) Tab(text: label)],
          ),
        ),
        Padding(padding: const EdgeInsets.all(MilkLinkSpacing.md), child: widget.tabs[_c.index].$2()),
      ]),
    );
  }
}
