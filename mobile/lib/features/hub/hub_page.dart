import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../../components/mobile_dialogs.dart';
import '../../navigation/mobile_nav.dart';

/// The Profile tab (donors, recipients) and the More tab (staff, admins):
/// the signed-in user, then every other page they may open, grouped by
/// section, then sign out. Full screen, with 48 dp rows.
class HubPage extends StatelessWidget {
  const HubPage({super.key, required this.auth});
  final AuthController auth;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    final nav = mobileNav(user);
    final theme = Theme.of(context);
    final scope = [...user.facilities, ...user.outposts];
    return ListView(padding: const EdgeInsets.only(bottom: MilkLinkSpacing.lg), children: [
      Container(
        color: MilkLinkColors.paleBlue.withValues(alpha: 0.6),
        padding: const EdgeInsets.all(MilkLinkSpacing.md),
        child: Row(children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: MilkLinkColors.primary,
            child: Text(user.fullName.isEmpty ? '?' : user.fullName[0].toUpperCase(),
                style: theme.textTheme.titleLarge?.copyWith(color: Colors.white)),
          ),
          const SizedBox(width: MilkLinkSpacing.md),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(user.fullName, style: theme.textTheme.titleMedium),
              Text('${statusLabel(user.role)} Â· ${user.username}', style: theme.textTheme.bodySmall),
              if (user.isStaff && user.permissions.isNotEmpty)
                Text(user.permissions.map((p) => permissionLabels[p] ?? p).join(', '), style: theme.textTheme.bodySmall),
              if (scope.isNotEmpty) Text(scope.join(', '), style: theme.textTheme.bodySmall),
            ]),
          ),
          StatusBadge(user.accountStatus),
        ]),
      ),
      for (final s in nav.sections) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(MilkLinkSpacing.md, MilkLinkSpacing.md, MilkLinkSpacing.md, 4),
          child: Text(s.title.toUpperCase(), style: theme.textTheme.labelMedium?.copyWith(color: MilkLinkColors.primary, letterSpacing: 0.8)),
        ),
        for (final m in s.modules)
          ListTile(
            leading: Icon(m.icon),
            title: Text(m.label),
            trailing: const Icon(Icons.chevron_right),
            minTileHeight: minTouchTarget,
            onTap: () => milkLinkGo(context, m.path),
          ),
      ],
      const Divider(height: 32),
      ListTile(
        leading: const Icon(Icons.logout, color: MilkLinkColors.error),
        title: const Text('Sign out', style: TextStyle(color: MilkLinkColors.error)),
        minTileHeight: minTouchTarget,
        onTap: () async {
          final ok = await showConfirmSheet(context,
              title: 'Sign out?', message: 'You will need your password to sign in again.', confirm: 'Sign out', destructive: true);
          if (ok) await auth.logout();
        },
      ),
    ]);
  }
}
