import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../navigation/mobile_nav.dart';

/// Android frame: compact header, bottom navigation (navigation rail when the
/// phone is landscape or on a tablet). The last tab is the hub (Profile or
/// More); pages opened from it keep that tab selected and show a back arrow.
class MobileShell extends StatelessWidget {
  const MobileShell({super.key, required this.auth, required this.location, required this.child});
  final AuthController auth;
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final nav = mobileNav(auth.user!);
    final current = Modules.forLocation(location);
    final tabIndex = nav.tabs.indexWhere((m) => m == current);
    final onTab = tabIndex >= 0 && location == current!.path;
    // Pages that are not tabs belong to the hub (or, for record details, to their list's tab).
    final selected = tabIndex >= 0 ? tabIndex : nav.tabs.length - 1;
    final wide = MediaQuery.sizeOf(context).width >= MobileTheme.railWidth;

    void select(int i) => milkLinkGo(context, nav.tabs[i].path);

    final header = AppBar(
      titleSpacing: onTab || current == null ? 16 : 0,
      automaticallyImplyLeading: false,
      leading: onTab || current == null
          ? null
          : IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              // A record detail goes back to its list; any other page to the hub.
              onPressed: () => milkLinkGo(context, location != current.path ? current.path : nav.hub.path),
            ),
      title: current == null || current == Modules.home
          ? Row(children: [
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(MilkLinkRadii.sm)),
                child: MilkLinkAssets.logo(height: 28),
              ),
              const SizedBox(width: 10),
              const Text('MilkLink'),
            ])
          : Text(current.label, overflow: TextOverflow.ellipsis),
      actions: [SyncIndicator(auth: auth), NotificationBell(auth: auth), const SizedBox(width: 4)],
    );

    Widget icon(MilkModule m) {
      if (centreActionKeys.contains(m.key)) {
        // The centre action is drawn as a filled circle so it stands out.
        return Container(
          width: 44,
          height: 44,
          decoration: const BoxDecoration(color: MilkLinkColors.primary, shape: BoxShape.circle),
          child: const Icon(Icons.add, color: Colors.white),
        );
      }
      return Icon(m.icon);
    }

    String label(MilkModule m) => mobileTabLabels[m.key] ?? m.label;

    if (wide) {
      return Scaffold(
        appBar: header,
        body: SafeArea(
          child: Row(children: [
            NavigationRail(
              selectedIndex: selected,
              labelType: NavigationRailLabelType.all,
              onDestinationSelected: select,
              destinations: [for (final m in nav.tabs) NavigationRailDestination(icon: icon(m), label: Text(label(m)))],
            ),
            const VerticalDivider(width: 1),
            Expanded(child: child),
          ]),
        ),
      );
    }

    return Scaffold(
      appBar: header,
      body: SafeArea(child: child),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: select,
        destinations: [for (final m in nav.tabs) NavigationDestination(icon: icon(m), label: label(m), tooltip: m.label)],
      ),
    );
  }
}
