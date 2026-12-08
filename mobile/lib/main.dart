import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import 'app/mobile_pages.dart';
import 'app/mobile_shell.dart';
import 'core/config/app_config.dart';
import 'push/fcm_push.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(MilkLinkApp(
    apiBaseUrl: AppConfig.apiBaseUrl,
    title: 'MilkLink',
    push: FcmPush(),
    shellBuilder: (context, auth, location, child) => MobileShell(auth: auth, location: location, child: child),
    platformPages: mobilePages,
  ));
}
