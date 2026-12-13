import 'package:flutter/material.dart';
import 'package:milklink_shared/milklink_shared.dart';

import '../features/account/account_mobile.dart';
import '../features/common/application_view.dart';
import '../features/content/content_reader_mobile.dart';
import '../features/donor/donor_pages.dart';
import '../features/hub/hub_page.dart';
import '../features/operations/batch_mobile.dart';
import '../features/operations/collection_mobile.dart';
import '../features/operations/storage_mobile.dart';
import '../features/recipient/recipient_pages.dart';
import '../features/recipient/request_milk_page.dart';
import '../features/reports/reports_mobile.dart';
import '../features/staff/donor_records.dart';
import '../features/staff/recipient_records.dart';
import '../features/staff/staff_home.dart';
import '../features/staff/staff_request_pages.dart';

/// Home for each portal, chosen from the signed-in account's linked profiles.
Widget mobileHome(AuthController auth) {
  final u = auth.user;
  if (u == null) return const SizedBox.shrink();
  return switch (portalOf(u)) {
    Portal.admin => AdminHome(auth: auth),
    Portal.staff || Portal.specializedStaff => StaffHome(auth: auth),
    Portal.donor => DonorHome(auth: auth),
    Portal.recipient => RecipientHome(auth: auth),
  };
}

String _kind(String? k) => k == 'donor' ? 'donor' : 'recipient';

/// Every signed-in mobile page (shared holds no portal screens since UI-6).
/// Order matters: fixed paths come before `:id` patterns (first match wins).
/// UI-4: navigation hubs. UI-5a: donor and recipient portals.
final PlatformPages mobilePages = {
  Modules.profile.path: (_, auth, __) => HubPage(auth: auth),
  Modules.more.path: (_, auth, __) => HubPage(auth: auth),
  Modules.home.path: (_, auth, __) => mobileHome(auth),
  Modules.reports.path: (_, auth, __) => ReportsMobile(auth: auth),
  Modules.myApplication.path: (_, auth, __) => MyApplicationMobile(auth: auth),

  // Donor
  Modules.donationHistory.path: (_, auth, p) => MyDonationsMobile(auth: auth, history: true, openId: p['id']),
  Modules.myDonations.path: (_, auth, __) => MyDonationsMobile(auth: auth),
  Modules.mySchedule.path: (_, auth, __) => MyScheduleMobile(auth: auth),
  Modules.screening.path: (_, auth, __) => ScreeningMobile(auth: auth),

  // Recipient
  Modules.myRequestHistory.path: (_, auth, __) => MyRequestsMobile(auth: auth, history: true),
  Modules.myRequests.path: (_, auth, __) => MyRequestsMobile(auth: auth),
  '${Modules.myRequests.path}/:id': (_, auth, p) => MyRequestDetailMobile(auth: auth, id: p['id']!),
  Modules.requestMilk.path: (_, auth, __) => RequestMilkMobile(auth: auth),
  Modules.childInfo.path: (_, auth, __) => ChildInfoMobile(auth: auth),
  Modules.assessment.path: (_, auth, __) => AssessmentMobile(auth: auth),

  // Staff and admin (UI-5b-1)
  Modules.approvals.path: (_, auth, __) => ApprovalsMobile(auth: auth),
  Modules.recipients.path: (_, auth, __) => RecipientsMobile(auth: auth),
  '${Modules.recipients.path}/:id': (_, auth, p) => RecipientRecordMobile(auth: auth, id: p['id']!),
  Modules.donors.path: (_, auth, __) => DonorsMobile(auth: auth),
  '${Modules.donors.path}/:id': (_, auth, p) => DonorRecordMobile(auth: auth, id: p['id']!),
  Modules.requests.path: (_, auth, p) => StaffRequestsMobile(auth: auth, status: p['status']),
  Modules.requestHistory.path: (_, auth, p) => StaffRequestsMobile(auth: auth, history: true, status: p['status']),
  '/app/applications/:kind': (_, auth, p) => ApplicationsMobile(auth: auth, kind: _kind(p['kind']), status: p['status']),
  '/app/applications/:kind/:id': (_, auth, p) => ApplicationDetailMobile(auth: auth, kind: _kind(p['kind']), id: p['id']!),

  // Operations (UI-5b-2). Fixed paths before their :id patterns.
  Modules.schedules.path: (_, auth, __) => SchedulesMobile(auth: auth),
  '/app/collections/new': (_, auth, p) => CollectionFormMobile(auth: auth, scheduleId: p['scheduleId'], donorId: p['donorId']),
  Modules.donations.path: (_, auth, __) => DonationsMobile(auth: auth),
  '${Modules.donations.path}/:id': (_, auth, p) => DonationDetailMobile(auth: auth, id: p['id']!),
  Modules.storage.path: (_, auth, __) => StorageMobile(auth: auth),
  Modules.batches.path: (_, auth, __) => BatchesMobile(auth: auth),
  '${Modules.batches.path}/new': (_, auth, __) => BatchCreateMobile(auth: auth),
  '${Modules.batches.path}/:id': (_, auth, p) => BatchDetailMobile(auth: auth, id: p['id']!),
  Modules.laboratory.path: (_, auth, __) => BatchesMobile(auth: auth, view: BatchView.laboratory),
  Modules.pasteurization.path: (_, auth, __) => BatchesMobile(auth: auth, view: BatchView.pasteurization),
  Modules.dispensing.path: (_, auth, p) => StaffRequestsMobile(auth: auth, view: RequestView.dispensing, status: p['status']),

  // Notifications link recipients to /app/requests/:id too; they see their own request page.
  '/app/requests/:id': (_, auth, p) => (auth.user?.isRecipient ?? false)
      ? MyRequestDetailMobile(auth: auth, id: p['id']!)
      : StaffRequestDetailMobile(auth: auth, id: p['id']!),

  // Account pages (UI-6).
  Modules.notifications.path: (_, auth, __) => NotificationsMobile(auth: auth),
  Modules.sync.path: (_, auth, __) => SyncMobile(auth: auth),
  Modules.news.path: (_, auth, __) => NewsMobile(auth: auth),
  // Full-screen announcement, article or event, pushed over its list.
  '${Modules.news.path}/:type/:id': (_, auth, p) => ContentDetailMobile(auth: auth, type: p['type']!, id: p['id']!),
  // Donor and recipient readers: one screen per content type.
  Modules.announcements.path: (_, auth, p) => ContentListMobile(auth: auth, type: 'announcements', openId: p['id']),
  Modules.articles.path: (_, auth, p) => ContentListMobile(auth: auth, type: 'articles', openId: p['id']),
  Modules.events.path: (_, auth, p) => ContentListMobile(auth: auth, type: 'events', openId: p['id']),
  Modules.myEvents.path: (_, auth, __) => MyEventsMobile(auth: auth),
  Modules.account.path: (_, auth, __) => AccountMobile(auth: auth),

  // Website-only modules: a link to one (for example from a notification)
  // explains that it is on the website instead of showing a blank page.
  for (final m in Modules.forPlatform(ModulePlatform.website))
    if (m.platform == ModulePlatform.website) m.path: (_, __, ___) => WebsiteOnlyMobile(module: m),
};
