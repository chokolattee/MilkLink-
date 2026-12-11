import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import '../apply/donor_application_screen.dart';
import '../apply/recipient_application_screen.dart';
import 'activation_page.dart';
import 'login_page.dart';

/// Android pages outside the portal: full-screen login, activation and the
/// phone application forms.
final mobileEntryPages = EntryPages(
  splash: (_) => const _MobileSplash(),
  notFound: (_) => const _MobileNotFound(),
  login: (_, auth) => LoginScreen(auth: auth),
  activation: (_, auth) => MobileActivationPage(auth: auth),
  applyDonor: (_, api, onExit) => DonorApplicationScreen(api: api, onExit: onExit),
  applyRecipient: (_, api, onExit) => RecipientApplicationScreen(api: api, onExit: onExit),
);

class _MobileSplash extends StatelessWidget {
  const _MobileSplash();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          MilkLinkAssets.logo(height: 110),
          const SizedBox(height: 24),
          const CircularProgressIndicator(),
        ]),
      ),
    );
  }
}

class _MobileNotFound extends StatelessWidget {
  const _MobileNotFound();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const EmptyState('This page is not available here.', icon: Icons.link_off),
            TextButton(onPressed: () => milkLinkGo(context, '/app/home'), child: const Text('Go to home')),
          ]),
        ),
      ),
    );
  }
}
