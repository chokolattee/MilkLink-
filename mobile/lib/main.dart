import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_mobile/ui_kit/ui_kit.dart';

import 'app/mobile_pages.dart';
import 'app/mobile_shell.dart';
import 'core/config/app_config.dart';
import 'features/auth/entry_pages.dart';
import 'push/fcm_push.dart';
import 'ui_kit/assistant_launcher.dart';
import 'ui_kit/theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MilkLinkApp(
    apiBaseUrl: AppConfig.apiBaseUrl,
    title: 'MilkLink',
    theme: MobileTheme.light(),
    entryPages: mobileEntryPages,
    push: FcmPush(),
    shellBuilder: (context, auth, location, child) => MobileShell(auth: auth, location: location, child: child),
    platformPages: mobilePages,
    overlay: (context, info, child) => AssistantLauncher(info: info, child: child),
  ));
}
