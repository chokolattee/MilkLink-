import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'app/web_pages.dart';
import 'core/config/app_config.dart';
import 'portal/web_portal_shell.dart';
import 'public/public_site.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MilkLinkApp(
    apiBaseUrl: AppConfig.apiBaseUrl,
    title: 'MilkLink | Pasig City Human Milk Bank',
    publicLandingWithAuth: (_, auth) => PublicSite(apiBaseUrl: AppConfig.apiBaseUrl, auth: auth),
    shellBuilder: (context, auth, location, child) => WebPortalShell(auth: auth, location: location, child: child),
    platformPages: webPages,
  ));
}
