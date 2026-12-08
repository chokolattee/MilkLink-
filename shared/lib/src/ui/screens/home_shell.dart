import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../assets.dart';
import '../../auth/app_user.dart';
import '../../auth/auth_controller.dart';
import '../widgets.dart';
import 'notification_screens.dart';

class ShellDestination {
  const ShellDestination(this.path, this.label, this.icon, {this.visible});
  final String path;
  final String label;
  final IconData icon;
  final bool Function(AppUser user)? visible;
}

/// Destinations available in Phase 3. Portal modules add theirs in later phases.
final shellDestinations = <ShellDestination>[
  const ShellDestination('/app/home', 'Dashboard', Icons.dashboard_outlined),
  ShellDestination('/app/my-application', 'My application', Icons.description_outlined,
      visible: (u) => u.role == 'Donor' || u.role == 'Recipient'),
  ShellDestination('/app/my-donations', 'My donations', Icons.water_drop_outlined, visible: (u) => u.role == 'Donor'),
  ShellDestination('/app/schedules', 'Pickup schedules', Icons.event_note_outlined,
      visible: (u) => u.can(['collection.manage'])),
  ShellDestination('/app/donations', 'Donations', Icons.inventory_2_outlined,
      visible: (u) => u.can(['collection.manage', 'storage.manage', 'laboratory.manage', 'donors.manage'])),
  ShellDestination('/app/my-requests', 'My milk requests', Icons.baby_changing_station_outlined, visible: (u) => u.role == 'Recipient'),
  ShellDestination('/app/requests', 'Milk requests', Icons.assignment_outlined,
      visible: (u) => u.can(['requests.manage', 'inventory.manage', 'delivery.manage'])),
  ShellDestination('/app/batches', 'Pasteurization batches', Icons.science_outlined,
      visible: (u) => u.can(['pasteurization.manage', 'laboratory.manage', 'inventory.manage', 'storage.manage'])),
  // Listed before '/app/storage' so the shared prefix highlights the right item.
  ShellDestination('/app/storage-units', 'Storage units', Icons.ac_unit, visible: (u) => u.isAdmin),
  ShellDestination('/app/storage', 'Milk storage', Icons.kitchen_outlined,
      visible: (u) => u.can(['storage.manage', 'inventory.manage', 'collection.manage', 'laboratory.manage', 'pasteurization.manage'])),
  ShellDestination('/app/applications/donor', 'Donor applications', Icons.volunteer_activism_outlined,
      visible: (u) => u.can(['donors.manage'])),
  ShellDestination('/app/applications/recipient', 'Recipient applications', Icons.child_care_outlined,
      visible: (u) => u.can(['recipients.manage'])),
  ShellDestination('/app/accounts', 'Account distribution', Icons.key_outlined,
      visible: (u) => u.can(['donors.manage', 'recipients.manage'])),
  ShellDestination('/app/reports', 'Reports', Icons.bar_chart_outlined, visible: (u) => u.isAdmin || (u.isStaff && u.permissions.isNotEmpty)),
  ShellDestination('/app/users', 'Users', Icons.manage_accounts_outlined, visible: (u) => u.isAdmin),
  const ShellDestination('/app/notifications', 'Notifications', Icons.notifications_outlined),
  const ShellDestination('/app/sync', 'Offline sync', Icons.cloud_sync_outlined),
  const ShellDestination('/app/news', 'News and events', Icons.campaign_outlined),
  ShellDestination('/app/content', 'Content management', Icons.edit_note, visible: (u) => u.isAdmin),
  const ShellDestination('/app/account', 'Account settings', Icons.settings_outlined),
];

/// Responsive frame: navigation rail on wide screens, drawer on phones.
class HomeShell extends StatelessWidget {
  const HomeShell({super.key, required this.auth, required this.location, required this.child});
  final AuthController auth;
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    final items = shellDestinations.where((d) => d.visible == null || d.visible!(user)).toList();
    final index = items.indexWhere((d) => location.startsWith(d.path)).clamp(0, items.length - 1);
    final wide = MediaQuery.sizeOf(context).width >= 900;

    final appBar = AppBar(
      title: Row(children: [
        Container(
          padding: const EdgeInsets.all(2),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(6)),
          child: MilkLinkAssets.logo(height: 30),
        ),
        const SizedBox(width: 10),
        const Text('MilkLink'),
      ]),
      actions: [
        if (wide) Center(child: Padding(padding: const EdgeInsets.only(right: 8), child: Text(user.fullName))),
        SyncIndicator(auth: auth),
        NotificationBell(auth: auth),
        IconButton(tooltip: 'Sign out', icon: const Icon(Icons.logout), onPressed: () => _logout(context)),
      ],
    );

    if (wide) {
      return Scaffold(
        appBar: appBar,
        body: Row(children: [
          NavigationRail(
            extended: MediaQuery.sizeOf(context).width >= 1200,
            selectedIndex: index,
            labelType: MediaQuery.sizeOf(context).width >= 1200 ? NavigationRailLabelType.none : NavigationRailLabelType.all,
            onDestinationSelected: (i) => context.go(items[i].path),
            destinations: items.map((d) => NavigationRailDestination(icon: Icon(d.icon), label: Text(d.label))).toList(),
          ),
          const VerticalDivider(width: 1),
          Expanded(child: child),
        ]),
      );
    }

    return Scaffold(
      appBar: appBar,
      drawer: NavigationDrawer(
        selectedIndex: index,
        onDestinationSelected: (i) {
          Navigator.pop(context);
          context.go(items[i].path);
        },
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(28, 16, 16, 8),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(user.fullName, style: Theme.of(context).textTheme.titleMedium),
              Text(user.role),
            ]),
          ),
          ...items.map((d) => NavigationDrawerDestination(icon: Icon(d.icon), label: Text(d.label))),
        ],
      ),
      body: child,
    );
  }

  Future<void> _logout(BuildContext context) async {
    final ok = await confirmDialog(context, title: 'Sign out?', message: 'You will need your password to sign in again.', confirm: 'Sign out');
    if (ok) await auth.logout();
  }
}
