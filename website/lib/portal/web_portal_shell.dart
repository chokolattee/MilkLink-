import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../navigation/web_nav.dart';
import 'member_site_shell.dart';

/// Desktop portal frame: collapsible grouped sidebar, top bar with breadcrumb,
/// notifications and profile menu, and a content workspace.
/// Expanded and large widths show the full sidebar, medium shows icons only,
/// and compact moves the sidebar into a drawer.
class WebPortalShell extends StatefulWidget {
  const WebPortalShell({super.key, required this.auth, required this.location, required this.child});
  final AuthController auth;
  final String location;
  final Widget child;

  @override
  State<WebPortalShell> createState() => _WebPortalShellState();
}

class _WebPortalShellState extends State<WebPortalShell> {
  /// Null means "follow the window width"; the toggle overrides it.
  bool? _collapsedByUser;

  @override
  Widget build(BuildContext context) {
    final user = widget.auth.user!;
    // Donors and recipients get the website frame (header links, no sidebar);
    // staff and admins keep the workspace below.
    final portal = portalOf(user);
    if (portal == Portal.donor || portal == Portal.recipient) {
      return MemberSiteShell(auth: widget.auth, location: widget.location, child: widget.child);
    }
    final groups = webNav(user);
    final current = Modules.forLocation(widget.location);
    final size = Breakpoints.ofContext(context);
    final compact = size == WindowClass.compact;
    final collapsed = !compact && (_collapsedByUser ?? size == WindowClass.medium);

    final sidebar = _Sidebar(
      auth: widget.auth,
      groups: groups,
      current: current,
      collapsed: compact ? false : collapsed,
      onSelect: (m) {
        if (compact) Navigator.of(context).maybePop();
        milkLinkGo(context, m.path);
      },
    );

    final topBar = _TopBar(
      auth: widget.auth,
      breadcrumb: [groupOf(groups, current), current?.label].whereType<String>().toList(),
      showMenu: compact,
      collapsed: collapsed,
      onToggle: compact ? null : () => setState(() => _collapsedByUser = !collapsed),
    );

    return Scaffold(
      backgroundColor: MilkLinkColors.paleBlue.withValues(alpha: 0.35),
      drawer: compact ? Drawer(width: 288, child: sidebar) : null,
      body: Row(children: [
        if (!compact) sidebar,
        Expanded(
          child: Column(children: [
            topBar,
            Expanded(
              child: Align(
                alignment: Alignment.topCenter,
                child: ConstrainedBox(constraints: const BoxConstraints(maxWidth: 1600), child: widget.child),
              ),
            ),
          ]),
        ),
      ]),
    );
  }
}

class _Sidebar extends StatelessWidget {
  const _Sidebar({required this.auth, required this.groups, required this.current, required this.collapsed, required this.onSelect});
  final AuthController auth;
  final List<NavGroup> groups;
  final MilkModule? current;
  final bool collapsed;
  final ValueChanged<MilkModule> onSelect;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 180),
      width: collapsed ? 76 : 272,
      color: MilkLinkColors.heading,
      // Lay out from the width actually given, not the target state: while the
      // sidebar widens from 76 px the labelled rows would not fit and overflow.
      child: LayoutBuilder(builder: (context, c) => _content(c.maxWidth < 200)),
    );
  }

  Widget _content(bool collapsed) {
    return Column(children: [
        Container(
          height: 72,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: MilkLinkSpacing.md),
          child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.all(3),
              decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(MilkLinkRadii.sm)),
              child: MilkLinkAssets.logo(height: 32),
            ),
            if (!collapsed) ...[
              const SizedBox(width: 12),
              const Expanded(
                child: Text('MilkLink', style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w700)),
              ),
            ],
          ]),
        ),
        const Divider(color: Colors.white24, height: 1),
        Expanded(
          child: ListView(padding: const EdgeInsets.symmetric(vertical: MilkLinkSpacing.sm), children: [
            for (final g in groups) ...[
              if (!collapsed)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 16, 6),
                  child: Text(g.title.toUpperCase(),
                      style: const TextStyle(color: Colors.white60, fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8)),
                )
              else
                const Divider(color: Colors.white12, indent: 16, endIndent: 16),
              for (final m in g.modules) _SidebarItem(module: m, selected: m == current, collapsed: collapsed, onTap: () => onSelect(m)),
            ],
          ]),
        ),
        const Divider(color: Colors.white24, height: 1),
        _SidebarProfile(auth: auth, collapsed: collapsed, selected: current == Modules.account, onTap: () => onSelect(Modules.account)),
      ]);
  }
}

/// Sidebar footer: the signed-in user's picture, name and role. Opens Account
/// settings. Collapsed, only the picture shows, with the name as a tooltip.
class _SidebarProfile extends StatelessWidget {
  const _SidebarProfile({required this.auth, required this.collapsed, required this.selected, required this.onTap});
  final AuthController auth;
  final bool collapsed;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: auth, // rebuilds when the picture or name changes
      builder: (context, _) {
        final user = auth.user;
        if (user == null) return const SizedBox.shrink();
        final avatar = CircleAvatar(
          radius: 19,
          backgroundColor: Colors.white,
          child: ProfileAvatar(api: auth.api, user: user, radius: 17),
        );
        final item = Padding(
          padding: const EdgeInsets.all(10),
          child: Material(
            color: selected ? MilkLinkColors.primary : Colors.transparent,
            borderRadius: BorderRadius.circular(MilkLinkRadii.md),
            child: InkWell(
              borderRadius: BorderRadius.circular(MilkLinkRadii.md),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
                  avatar,
                  if (!collapsed) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        Text(user.fullName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600, fontSize: 14)),
                        Text(statusLabel(user.role),
                            maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Colors.white70, fontSize: 12)),
                      ]),
                    ),
                  ],
                ]),
              ),
            ),
          ),
        );
        return collapsed ? Tooltip(message: '${user.fullName} · Account settings', child: item) : item;
      },
    );
  }
}

class _SidebarItem extends StatelessWidget {
  const _SidebarItem({required this.module, required this.selected, required this.collapsed, required this.onTap});
  final MilkModule module;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : Colors.white70;
    final item = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: selected ? MilkLinkColors.primary : Colors.transparent,
        borderRadius: BorderRadius.circular(MilkLinkRadii.md),
        child: InkWell(
          borderRadius: BorderRadius.circular(MilkLinkRadii.md),
          onTap: onTap,
          child: SizedBox(
            height: 44,
            child: Row(mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              if (!collapsed) const SizedBox(width: 12),
              Icon(module.icon, color: color, size: 22),
              if (!collapsed) ...[
                const SizedBox(width: 14),
                Expanded(
                  child: Text(module.label,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: color, fontWeight: selected ? FontWeight.w600 : FontWeight.w500, fontSize: 14)),
                ),
              ],
            ]),
          ),
        ),
      ),
    );
    return collapsed ? Tooltip(message: module.label, child: item) : item;
  }
}

class _TopBar extends StatelessWidget {
  const _TopBar({required this.auth, required this.breadcrumb, required this.showMenu, required this.collapsed, this.onToggle});
  final AuthController auth;
  final List<String> breadcrumb;
  final bool showMenu;
  final bool collapsed;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    final theme = Theme.of(context);
    return Material(
      color: Colors.white,
      elevation: 0.5,
      child: SizedBox(
        height: 64,
        child: Row(children: [
          const SizedBox(width: 8),
          if (showMenu)
            Builder(builder: (c) => IconButton(tooltip: 'Menu', icon: const Icon(Icons.menu), onPressed: () => Scaffold.of(c).openDrawer()))
          else
            IconButton(
              tooltip: collapsed ? 'Expand sidebar' : 'Collapse sidebar',
              icon: Icon(collapsed ? Icons.menu_open : Icons.menu),
              onPressed: onToggle,
            ),
          const SizedBox(width: 8),
          Expanded(
            child: Row(children: [
              for (var i = 0; i < breadcrumb.length; i++) ...[
                if (i > 0) const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.chevron_right, size: 18)),
                Flexible(
                  child: Text(
                    breadcrumb[i],
                    overflow: TextOverflow.ellipsis,
                    style: i == breadcrumb.length - 1 ? theme.textTheme.titleMedium : theme.textTheme.bodyMedium,
                  ),
                ),
              ],
            ]),
          ),
          NotificationBell(auth: auth),
          const SizedBox(width: 4),
          PopupMenuButton<String>(
            tooltip: 'Account',
            offset: const Offset(0, 56),
            onSelected: (v) async {
              if (v == 'account') milkLinkGo(context, Modules.account.path);
              if (v == 'logout') {
                final ok = await confirmDialog(context,
                    title: 'Sign out?', message: 'You will need your password to sign in again.', confirm: 'Sign out');
                if (ok && context.mounted) {
                  // Website: land on the public page (not the login modal) after signing out.
                  milkLinkGo(context, '/');
                  await auth.logout();
                }
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(enabled: false, child: Text('${user.fullName}\n${user.role}')),
              const PopupMenuDivider(),
              const PopupMenuItem(value: 'account', child: ListTile(leading: Icon(Icons.settings_outlined), title: Text('Account settings'))),
              const PopupMenuItem(value: 'logout', child: ListTile(leading: Icon(Icons.logout), title: Text('Sign out'))),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Row(children: [
                // Rebuilds when the picture changes in Account settings.
                ListenableBuilder(
                  listenable: auth,
                  builder: (_, __) => ProfileAvatar(api: auth.api, user: auth.user ?? user, radius: 17),
                ),
                if (MediaQuery.sizeOf(context).width >= Breakpoints.expanded) ...[
                  const SizedBox(width: 10),
                  Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(user.fullName, style: theme.textTheme.titleSmall),
                    Text(user.role, style: theme.textTheme.bodySmall),
                  ]),
                ],
                const Icon(Icons.arrow_drop_down),
              ]),
            ),
          ),
          const SizedBox(width: 8),
        ]),
      ),
    );
  }
}
