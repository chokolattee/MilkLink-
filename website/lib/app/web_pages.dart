import 'package:milklink_shared/milklink_shared.dart';

import '../features/account/account_pages.dart';
import '../features/admin/admin_pages.dart';
import '../features/admin/report_access_page.dart';
import '../features/admin/user_pages.dart';
import '../features/applications/application_pages.dart';
import '../features/collection/collection_pages.dart';
import '../features/content/content_detail_page.dart';
import '../features/content/content_pages.dart';
import '../features/content/reader_pages.dart';
import '../features/dashboard/dashboard_page.dart';
import '../features/donor/donor_pages.dart';
import '../features/donors/donor_management.dart';
import '../features/operations/batch_pages.dart';
import '../features/operations/operations_pages.dart';
import '../features/operations/storage_pages.dart';
import '../features/recipients/recipient_pages.dart';
import '../features/reports/reports_page.dart';
import '../features/requests/request_pages.dart';
import '../features/settings/site_settings_page.dart';

String _kind(String? raw) => raw == 'recipient' ? 'recipient' : 'donor';

/// The website's own pages. They replace the legacy shared screens at the same
/// paths. Fixed paths come before `:id` patterns (first match wins).
/// Every website sidebar module is listed here (checked by web_pages_test.dart);
/// only mobile-only paths such as /app/sync still fall through to shared routes.
final PlatformPages webPages = {
  // Everyone
  Modules.home.path: (_, auth, __) => DashboardPage(auth: auth),

  // Donor
  Modules.myApplication.path: (_, auth, __) => MyApplicationPage(auth: auth),
  Modules.screening.path: (_, auth, __) => ScreeningPage(auth: auth),
  Modules.mySchedule.path: (_, auth, __) => MySchedulePage(auth: auth),
  Modules.donationHistory.path: (_, auth, p) => MyDonationsPage(auth: auth, history: true, openId: p.query['id']),
  Modules.myDonations.path: (_, auth, __) => MyDonationsPage(auth: auth),

  // Recipient
  Modules.childInfo.path: (_, auth, __) => ChildInfoPage(auth: auth),
  Modules.assessment.path: (_, auth, __) => AssessmentPage(auth: auth),
  Modules.requestMilk.path: (_, auth, __) => RequestMilkPage(auth: auth),
  Modules.myRequestHistory.path: (_, auth, __) => MyRequestsPage(auth: auth, history: true),
  Modules.myRequests.path: (_, auth, __) => MyRequestsPage(auth: auth),

  // Requests and distribution
  Modules.requests.path: (_, auth, p) => RequestsPage(auth: auth, status: p.query['status']),
  '/app/requests/:id': (_, auth, p) => RequestWorkspace(auth: auth, id: p['id']!),
  Modules.requestHistory.path: (_, auth, p) => RequestsPage(auth: auth, view: RequestView.history, status: p.query['status']),
  Modules.dispensing.path: (_, auth, p) => RequestsPage(auth: auth, view: RequestView.dispensing, status: p.query['status']),

  // Records
  Modules.recipients.path: (_, auth, __) => RecipientManagementPage(auth: auth),
  '/app/recipients/:id': (_, auth, p) => RecipientRecordPage(auth: auth, id: p['id']!),
  Modules.donors.path: (_, auth, p) => DonorManagementPage(auth: auth, eligibility: p.query['eligibilityStatus']),
  '/app/donors/:id': (_, auth, p) => DonorRecordPage(auth: auth, id: p['id']!),
  '/app/applications/:kind': (_, auth, p) => ApplicationsPage(auth: auth, kind: _kind(p['kind']), status: p.query['status']),
  '/app/applications/:kind/:id': (_, auth, p) => ApplicationWorkspace(auth: auth, kind: _kind(p['kind']), id: p['id']!),

  // Collection
  Modules.schedules.path: (_, auth, __) => SchedulesPage(auth: auth),
  '/app/collections/new': (_, auth, p) => CollectionFormPage(auth: auth, scheduleId: p.query['scheduleId'], donorId: p.query['donorId']),
  Modules.donations.path: (_, auth, __) => DonationsPage(auth: auth),
  '/app/donations/:id': (_, auth, p) => DonationWorkspace(auth: auth, id: p['id']!),

  // Specialized operations
  Modules.batches.path: (_, auth, __) => BatchesPage(auth: auth),
  '/app/batches/new': (_, auth, __) => BatchCreatePage(auth: auth),
  '/app/batches/:id': (_, auth, p) => BatchWorkspace(auth: auth, id: p['id']!),
  Modules.laboratory.path: (_, auth, __) => BatchStagePage(auth: auth, view: BatchView.laboratory),
  Modules.pasteurization.path: (_, auth, __) => BatchStagePage(auth: auth, view: BatchView.pasteurization),
  Modules.storage.path: (_, auth, __) => StoragePage(auth: auth),

  // Information
  Modules.news.path: (_, auth, p) => NewsPage(auth: auth, type: p.query['type']),
  // Full-page announcement, article or event (readers), and the Content Management view of one.
  '${Modules.news.path}/:type/:id': (_, auth, p) => ContentDetailPage(auth: auth, type: p['type']!, id: p['id']!),
  '${Modules.content.path}/:type/:id': (_, auth, p) => ContentDetailPage(auth: auth, type: p['type']!, id: p['id']!, admin: true),
  // Donor and recipient readers: one page per content type.
  Modules.announcements.path: (_, auth, p) => ContentReaderPage(auth: auth, type: 'announcements', openId: p.query['id']),
  Modules.articles.path: (_, auth, p) => ContentReaderPage(auth: auth, type: 'articles', openId: p.query['id']),
  Modules.events.path: (_, auth, p) => ContentReaderPage(auth: auth, type: 'events', openId: p.query['id']),
  Modules.myEvents.path: (_, auth, __) => MyEventsPage(auth: auth),
  Modules.content.path: (_, auth, p) => ContentManagementPage(auth: auth, type: p.query['type']),
  Modules.reports.path: (_, auth, __) => ReportsPage(auth: auth),

  // Account
  Modules.notifications.path: (_, auth, __) => NotificationsPage(auth: auth),
  Modules.account.path: (_, auth, __) => AccountSettingsPage(auth: auth),

  // Administration
  Modules.users.path: (_, auth, __) => UserManagementPage(auth: auth),
  Modules.accounts.path: (_, auth, p) => AccountDistributionPage(auth: auth, kind: p.query['kind']),
  Modules.storageUnits.path: (_, auth, __) => StorageUnitsPage(auth: auth),
  Modules.staff.path: (_, auth, __) => StaffManagementPage(auth: auth),
  Modules.outposts.path: (_, auth, __) => OutpostsPage(auth: auth),
  Modules.auditLogs.path: (_, auth, __) => AuditLogsPage(auth: auth),
  Modules.siteSettings.path: (_, auth, __) => SiteSettingsPage(auth: auth),
  Modules.reportAccess.path: (_, auth, __) => ReportAccessPage(auth: auth),
};
