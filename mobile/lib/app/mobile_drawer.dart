import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import '../components/mobile_dialogs.dart';
import '../features/account/edit_profile_mobile.dart';
import '../navigation/mobile_nav.dart';

/// Slide-out menu: the signed-in user (picture, name, username, role), the
/// bottom-bar pages, every hub page grouped by section, then sign out.
/// Shows only pages the user may already open; no new routes.
class MobileDrawer extends StatelessWidget {
  const MobileDrawer({super.key, required this.auth, required this.nav, required this.current});
  final AuthController auth;
  final MobileNav nav;
  final MilkModule? current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    void go(String path) {
      Scaffold.of(context).closeDrawer();
      milkLinkGo(context, path);
    }

    Widget item(MilkModule m) => ListTile(
          leading: Icon(m.icon, color: m == current ? MilkLinkColors.primary : null),
          title: Text(mobileTabLabels[m.key] ?? m.label,
              style: TextStyle(fontWeight: m == current ? FontWeight.w700 : FontWeight.w500)),
          selected: m == current,
          selectedTileColor: MilkLinkColors.paleBlue,
          minTileHeight: minTouchTarget,
          onTap: () => go(m.path),
        );

    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(text.toUpperCase(),
              style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 0.8, fontWeight: FontWeight.w600, color: MilkLinkColors.text)),
        );

    return Drawer(
      child: ListenableBuilder(
        listenable: auth,
        builder: (context, _) {
          final user = auth.user;
          if (user == null) return const SizedBox.shrink();
          return ListView(padding: EdgeInsets.zero, children: [
            // Header: picture, name, username and role.
            Container(
              padding: EdgeInsets.fromLTRB(16, MediaQuery.paddingOf(context).top + 20, 16, 16),
              color: MilkLinkColors.primary,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                InkResponse(
                  onTap: () => go(nav.hub.path),
                  radius: 40,
                  child: CircleAvatar(
                    radius: 35,
                    backgroundColor: Colors.white,
                    child: ProfileAvatar(api: auth.api, user: user, radius: 32),
                  ),
                ),
                const SizedBox(height: 12),
                Text(user.fullName,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
                Text('@${user.username} · ${statusLabel(user.role)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(color: Colors.white.withValues(alpha: 0.9))),
                const SizedBox(height: 8),
                TextButton.icon(
                  style: TextButton.styleFrom(foregroundColor: Colors.white, padding: EdgeInsets.zero),
                  onPressed: () {
                    // Close first (closing is animated, so the context is still valid
                    // for the push), then open Edit profile on the root navigator.
                    Scaffold.of(context).closeDrawer();
                    openEditProfile(context, auth).ignore();
                  },
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  label: const Text('Edit profile'),
                ),
              ]),
            ),
            for (final m in nav.tabs) item(m),
            for (final s in nav.sections)
              if (s.modules.isNotEmpty) ...[
                const Divider(height: 1),
                heading(s.title),
                for (final m in s.modules) item(m),
              ],
            const Divider(height: 1),
            ListTile(
              leading: const Icon(Icons.logout, color: MilkLinkColors.error),
              title: const Text('Sign out', style: TextStyle(color: MilkLinkColors.error)),
              minTileHeight: minTouchTarget,
              onTap: () async {
                // Ask while the drawer is still open: its context goes away once it closes.
                final ok = await showConfirmSheet(context,
                    title: 'Sign out?', message: 'You will need your password to sign in again.', confirm: 'Sign out', destructive: true);
                if (!ok) return;
                if (context.mounted) Scaffold.of(context).closeDrawer();
                await auth.logout();
              },
            ),
            SizedBox(height: MediaQuery.paddingOf(context).bottom + 16),
          ]);
        },
      ),
    );
  }
}
