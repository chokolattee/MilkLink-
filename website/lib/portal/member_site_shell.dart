import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../navigation/web_nav.dart';

/// Frame of the donor and recipient website. It continues the public landing
/// page: a white header with the logo on the left, horizontal links, and the
/// notification bell and profile menu on the right. Narrow windows move the
/// links into a side menu. Pages below render in the website style
/// because they sit inside [MemberSite].
class MemberSiteShell extends StatelessWidget {
  const MemberSiteShell({super.key, required this.auth, required this.location, required this.child});
  final AuthController auth;
  final String location;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    final current = Modules.forLocation(location);
    final links = memberHeaderLinks(user);
    final profile = memberProfileLinks(user);
    final compact = MediaQuery.sizeOf(context).width < Breakpoints.expanded;
    return Scaffold(
      backgroundColor: Colors.white,
      endDrawer: compact ? _MenuDrawer(auth: auth, links: links, profile: profile, current: current) : null,
      body: Column(children: [
        _Header(auth: auth, links: links, profile: profile, current: current, compact: compact),
        MemberNotificationBanner(auth: auth, location: location),
        Expanded(child: MemberSite(child: child)),
      ]),
    );
  }
}

Future<void> _signOut(BuildContext context, AuthController auth) async {
  final ok = await confirmDialog(context, title: 'Sign out?', message: 'You will need your password to sign in again.', confirm: 'Sign out');
  if (ok && context.mounted) {
    // Website: land on the public page (not the login modal) after signing out.
    milkLinkGo(context, '/');
    await auth.logout();
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.auth, required this.links, required this.profile, required this.current, required this.compact});
  final AuthController auth;
  final List<HeaderLink> links;
  final List<MilkModule> profile;
  final MilkModule? current;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final showTagline = !compact && width >= 1320;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(bottom: BorderSide(color: MilkLinkColors.cardBorder)),
        boxShadow: [BoxShadow(color: MilkLinkColors.shadow.withValues(alpha: 0.06), blurRadius: 12, offset: const Offset(0, 3))],
      ),
      child: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1440),
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: memberGutter(context), vertical: compact ? 8 : 12),
              child: Row(children: [
                Flexible(
                  child: InkWell(
                    onTap: () => milkLinkGo(context, Modules.home.path),
                    borderRadius: BorderRadius.circular(8),
                    child: Semantics(
                      label: 'MilkLink home',
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        MilkLinkAssets.logo(height: compact ? 40 : 48),
                        const SizedBox(width: 12),
                        Flexible(
                          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text('MilkLink',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleLarge?.copyWith(color: MilkLinkColors.heading, fontWeight: FontWeight.w700, height: 1.15)),
                            if (showTagline)
                              Text('Pasig City Human Milk Bank',
                                  maxLines: 1, style: theme.textTheme.bodySmall?.copyWith(color: MilkLinkColors.primary, fontWeight: FontWeight.w500)),
                          ]),
                        ),
                      ]),
                    ),
                  ),
                ),
                const Spacer(),
                if (!compact)
                  for (final l in links) _HeaderLinkButton(link: l, current: current),
                const SizedBox(width: 8),
                MemberNotificationBell(auth: auth),
                if (compact)
                  Builder(
                    builder: (c) => IconButton(tooltip: 'Menu', onPressed: () => Scaffold.of(c).openEndDrawer(), icon: const Icon(Icons.menu)),
                  )
                else
                  _ProfileMenu(auth: auth, profile: profile),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// A header link: underlined when it holds the current page; a dropdown
/// when it holds several pages.
class _HeaderLinkButton extends StatelessWidget {
  const _HeaderLinkButton({required this.link, required this.current});
  final HeaderLink link;
  final MilkModule? current;

  @override
  Widget build(BuildContext context) {
    final selected = link.modules.contains(current);
    final style = TextStyle(
      fontWeight: FontWeight.w600,
      color: selected ? MilkLinkColors.primary : MilkLinkColors.heading,
    );
    Widget label(bool dropdown) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Text(link.label, style: style),
              if (dropdown) Icon(Icons.expand_more, size: 18, color: style.color),
            ]),
            const SizedBox(height: 4),
            Container(height: 3, width: 24, color: selected ? MilkLinkColors.accent : Colors.transparent),
          ]),
        );
    if (link.modules.length == 1) {
      final m = link.modules.first;
      return InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => milkLinkGo(context, m.path),
        child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Center(child: label(false))),
      );
    }
    return PopupMenuButton<MilkModule>(
      tooltip: link.label,
      offset: const Offset(0, 48),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
      onSelected: (m) => milkLinkGo(context, m.path),
      itemBuilder: (_) => [
        for (final m in link.modules)
          PopupMenuItem(
            value: m,
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(m.icon, color: MilkLinkColors.primary),
              title: Text(m.label, style: TextStyle(fontWeight: m == current ? FontWeight.w700 : FontWeight.w500)),
            ),
          ),
      ],
      child: ConstrainedBox(constraints: const BoxConstraints(minHeight: 48), child: Center(child: label(true))),
    );
  }
}

class _ProfileMenu extends StatelessWidget {
  const _ProfileMenu({required this.auth, required this.profile});
  final AuthController auth;
  final List<MilkModule> profile;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    return PopupMenuButton<String>(
      tooltip: 'Profile and account',
      offset: const Offset(0, 52),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(MilkLinkRadii.lg)),
      onSelected: (v) {
        if (v == 'logout') {
          _signOut(context, auth);
        } else {
          milkLinkGo(context, v);
        }
      },
      itemBuilder: (_) => [
        // Who is signed in: picture, name and portal. Not selectable.
        PopupMenuItem(
          enabled: false,
          child: Row(children: [
            // Menu items are built each time it opens: read the latest picture.
            ProfileAvatar(api: auth.api, user: auth.user ?? user, radius: 20),
            const SizedBox(width: 12),
            Flexible(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text(user.fullName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: MilkLinkColors.heading, fontWeight: FontWeight.w600)),
                Text(portalOf(user) == Portal.donor ? 'Milk donor' : 'Recipient family',
                    style: const TextStyle(color: MilkLinkColors.text, fontSize: 12)),
              ]),
            ),
          ]),
        ),
        const PopupMenuDivider(),
        for (final m in profile)
          PopupMenuItem(value: m.path, child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(m.icon), title: Text(m.label))),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'logout', child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.logout), title: Text('Sign out'))),
      ],
      child: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          // Rebuilds when the picture changes on My Profile.
          ListenableBuilder(
            listenable: auth,
            builder: (_, __) => ProfileAvatar(api: auth.api, user: auth.user ?? user, radius: 19),
          ),
          const Icon(Icons.arrow_drop_down, color: MilkLinkColors.heading),
        ]),
      ),
    );
  }
}

/// Side menu for narrow windows: every header link, then the profile menu.
class _MenuDrawer extends StatelessWidget {
  const _MenuDrawer({required this.auth, required this.links, required this.profile, required this.current});
  final AuthController auth;
  final List<HeaderLink> links;
  final List<MilkModule> profile;
  final MilkModule? current;

  @override
  Widget build(BuildContext context) {
    final user = auth.user!;
    Widget item(MilkModule m) => ListTile(
          leading: Icon(m.icon, color: m == current ? MilkLinkColors.primary : null),
          title: Text(m.label, style: TextStyle(fontWeight: m == current ? FontWeight.w700 : FontWeight.w500)),
          selected: m == current,
          onTap: () {
            Navigator.of(context).pop();
            milkLinkGo(context, m.path);
          },
        );
    Widget heading(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Text(text.toUpperCase(),
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.8, color: MilkLinkColors.text)),
        );
    return Drawer(
      width: 300,
      child: SafeArea(
        child: ListView(children: [
          ListTile(
            leading: ProfileAvatar(api: auth.api, user: user, radius: 20),
            title: Text(user.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(portalOf(user) == Portal.donor ? 'Milk donor' : 'Recipient family'),
          ),
          const Divider(),
          for (final l in links) ...[
            if (l.modules.length > 1) heading(l.label),
            for (final m in l.modules) item(m),
          ],
          heading('Profile and account'),
          for (final m in profile) item(m),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Sign out'),
            // The confirmation opens over the menu, so the menu's context stays valid.
            onTap: () => _signOut(context, auth),
          ),
        ]),
      ),
    );
  }
}
