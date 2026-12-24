/// MilkLink shared package: everything both apps need that is not UI.
///
/// API client, authentication, roles and access rules, business rules,
/// contracts and bilingual strings, offline queue, live notifications,
/// routing glue, brand tokens (colours, type, spacing) and assets.
/// Screens, widgets, navigation and ThemeData live in `mobile/` and `website/`.
library milklink_shared;

export 'src/theme/milklink_colors.dart';
export 'src/theme/milklink_theme.dart';
export 'src/assets.dart';
export 'src/api/api_client.dart';
export 'src/auth/token_store.dart';
export 'src/auth/app_user.dart';
export 'src/auth/auth_controller.dart';
export 'src/profile/account_profile.dart';
export 'src/util/common.dart';
export 'src/util/links.dart';
export 'src/util/file_pick.dart';
export 'src/content/content_format.dart';
export 'src/chat/chat_controller.dart';
export 'src/chat/chat_panel.dart';
export 'src/chat/milklink_mascot.dart';
export 'src/app/milklink_app.dart';
export 'src/forms/contract.dart';
export 'src/forms/strings.dart';
export 'src/forms/application_models.dart';
export 'src/design/tokens.dart';
export 'src/rules/modules.dart';
export 'src/rules/permissions.dart';
// Request, collection, storage, batch and report rules. They mirror the backend checks.
export 'src/rules/operation_rules.dart';
export 'src/rules/request_timeline.dart';
export 'src/rules/application_rules.dart';
export 'src/rules/portal_rules.dart';
export 'src/rules/personnel_rules.dart';
export 'src/rules/child_rules.dart';
export 'src/rules/processing_rules.dart';
// Donor screening, donation and storage stages, expiration, recipient requirements, profile QR.
export 'src/rules/workflow_rules.dart';
export 'src/profile/profile_qr.dart';
export 'src/offline/offline_queue.dart';
export 'src/realtime/notification_center.dart';
