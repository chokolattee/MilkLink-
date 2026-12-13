import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'app/web_pages.dart';
import 'core/config/app_config.dart';
import 'features/content/content_detail_page.dart';
import 'features/auth/entry_pages.dart';
import 'portal/web_portal_shell.dart';
import 'public/public_site.dart';
import 'ui_kit/assistant_launcher.dart';
import 'ui_kit/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MilkLinkApp(
    apiBaseUrl: AppConfig.apiBaseUrl,
    title: 'MilkLink | Pasig City Human Milk Bank',
    theme: WebTheme.light(),
    entryPages: webEntryPages,
    publicLandingWithAuth: (_, auth) => PublicSite(apiBaseUrl: AppConfig.apiBaseUrl, auth: auth),
    shellBuilder: (context, auth, location, child) => WebPortalShell(auth: auth, location: location, child: child),
    platformPages: webPages,
    publicContentPage: (_, auth, type, id) => PublicContentPage(auth: auth, type: type, id: id),
    overlay: (context, info, child) => AssistantLauncher(info: info, child: child),
  ));
}
