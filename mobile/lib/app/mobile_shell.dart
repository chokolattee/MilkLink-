import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../navigation/mobile_nav.dart';
import 'mobile_drawer.dart';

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
    final user = auth.user!;
    final nav = mobileNav(user);
    final current = Modules.forLocation(location);
    final tabIndex = nav.tabs.indexWhere((m) => m == current);
    final onTab = tabIndex >= 0 && location == current!.path;
    // Pages that are not tabs belong to the hub (or, for record details, to their list's tab).
    final selected = tabIndex >= 0 ? tabIndex : nav.tabs.length - 1;
    final wide = MediaQuery.sizeOf(context).width >= MobileTheme.railWidth;

    void select(int i) => milkLinkGo(context, nav.tabs[i].path);

    final header = AppBar(
      titleSpacing: 0,
      automaticallyImplyLeading: false,
      // Tab pages: menu button opens the drawer. Other pages keep Back; the
      // drawer still opens with an edge swipe.
      leading: onTab || current == null
          ? Builder(
              builder: (c) => IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(c).openDrawer()),
            )
          : IconButton(
              tooltip: 'Back',
              icon: const Icon(Icons.arrow_back),
              // A pushed page (content detail) returns to the page underneath with its
              // state kept. Otherwise a record detail goes back to its list; any other page to the hub.
              onPressed: () => milkLinkBack(context, location != current.path ? current.path : nav.hub.path),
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
      actions: [
        SyncIndicator(auth: auth),
        NotificationBell(auth: auth),
        // Profile picture: opens the hub (Profile or More). Rebuilds when the picture changes.
        IconButton(
          tooltip: 'Profile',
          onPressed: () => milkLinkGo(context, nav.hub.path),
          icon: ListenableBuilder(
            listenable: auth,
            builder: (_, __) => CircleAvatar(
              radius: 16,
              backgroundColor: Colors.white,
              child: ProfileAvatar(api: auth.api, user: auth.user ?? user, radius: 14),
            ),
          ),
        ),
        const SizedBox(width: 4),
      ],
    );

    final drawer = MobileDrawer(auth: auth, nav: nav, current: current);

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
        drawer: drawer,
        body: SafeArea(
          child: Row(children: [
            NavigationRail(
              selectedIndex: selected,
              labelType: NavigationRailLabelType.all,
              // Profile picture above the destinations: opens the hub (Profile or More).
              leading: Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 4),
                child: Tooltip(
                  message: 'Profile',
                  child: InkResponse(
                    onTap: () => milkLinkGo(context, nav.hub.path),
                    radius: 28,
                    child: ListenableBuilder(
                      listenable: auth,
                      builder: (_, __) => ProfileAvatar(api: auth.api, user: auth.user ?? user, radius: 22),
                    ),
                  ),
                ),
              ),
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
      drawer: drawer,
      body: SafeArea(child: child),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selected,
        onDestinationSelected: select,
        destinations: [for (final m in nav.tabs) NavigationDestination(icon: icon(m), label: label(m), tooltip: m.label)],
      ),
    );
  }
}
