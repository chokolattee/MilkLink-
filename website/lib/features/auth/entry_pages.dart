import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/ui_kit/ui_kit.dart';

import '../../core/config/app_config.dart';
import '../../public/public_site.dart';
import '../apply/donor_application_screen.dart';
import '../apply/recipient_application_screen.dart';
import 'activation_page.dart';

/// Website pages outside the portal. Login is a modal over the landing page,
/// so `/login` shows the landing page (the router opens the modal).
final webEntryPages = EntryPages(
  splash: (_) => const _WebSplash(),
  notFound: (_) => const _WebNotFound(),
  login: (_, auth) => PublicSite(apiBaseUrl: AppConfig.apiBaseUrl, auth: auth),
  activation: (_, auth) => WebActivationPage(auth: auth),
  applyDonor: (_, api, onExit) => DonorApplicationScreen(api: api, onExit: onExit),
  applyRecipient: (_, api, onExit) => RecipientApplicationScreen(api: api, onExit: onExit),
);

class _WebSplash extends StatelessWidget {
  const _WebSplash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          MilkLinkAssets.logo(height: 120),
          const SizedBox(height: 16),
          Text('MilkLink – Pasig City Human Milk Bank', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 24),
          const SizedBox(width: 240, child: LinearProgressIndicator()),
        ]),
      ),
    );
  }
}

class _WebNotFound extends StatelessWidget {
  const _WebNotFound();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MilkLinkColors.background,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(40),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                const EmptyState('This page is not available on the website.', icon: Icons.link_off),
                Wrap(spacing: 12, children: [
                  OutlinedButton(onPressed: () => milkLinkGo(context, '/'), child: const Text('Go to the homepage')),
                  FilledButton(onPressed: () => milkLinkGo(context, '/app/home'), child: const Text('Go to my dashboard')),
                ]),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}
