import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/navigation/mobile_nav.dart';
import 'package:milklink_shared/milklink_shared.dart';

AppUser user(String role, [List<String> permissions = const []]) => AppUser.fromJson({
      '_id': 'u1',
      'fullName': 'Ana Santos',
      'username': 'asantos1234',
      // Shorthand: 'Donor'/'Recipient' means a User account with that linked profile.
      'role': role == 'Donor' || role == 'Recipient' ? 'User' : role,
      if (role == 'Donor') 'donor': 'd1',
      if (role == 'Recipient') 'recipient': 'r1',
      'accountStatus': 'Active',
      'permissions': permissions,
      'mustChangePassword': false,
      'activationRequired': false,
      'emailNotifications': {'enabled': false},
    });

List<String> keys(List<MilkModule> m) => m.map((e) => e.key).toList();

final everyone = [
  user('Donor'),
  user('Recipient'),
  user('Staff', ['requests.manage', 'recipients.manage']),
  user('Staff', ['laboratory.manage']),
  user('Staff', ['collection.manage', 'storage.manage', 'inventory.manage', 'delivery.manage']),
  user('Admin'),
  user('SuperAdmin'),
];

void main() {
  test('donors end on Profile, which holds their application, alerts and sync', () {
    final nav = mobileNav(user('Donor'));
    expect(keys(nav.tabs).first, 'home');
    expect(keys(nav.tabs), ['home', 'my-schedule', 'donation-history', 'events', 'profile']);
    expect(nav.hub, Modules.profile);
    expect(keys(nav.hubModules),
        containsAll(['my-application', 'screening', 'my-donations', 'my-events', 'announcements', 'articles', 'notifications', 'sync', 'account']));
    expect(keys(nav.hubModules), isNot(contains('requests')));
    expect(keys(nav.hubModules), isNot(contains('news')));
  });

  test('recipients end on Profile and put their requests up front', () {
    final nav = mobileNav(user('Recipient'));
    expect(keys(nav.tabs), ['home', 'my-requests', 'request-milk', 'my-request-history', 'profile']);
    expect(centreActionKeys, contains(nav.tabs[2].key));
    expect(keys(nav.hubModules), containsAll(['my-application', 'child', 'assessment', 'events', 'my-events', 'announcements', 'articles']));
    expect(keys(nav.hubModules), isNot(contains('donation-history')));
  });

  test('staff keep the combined News page and never see the member readers', () {
    final k = keys(mobileNav(user('Staff', ['requests.manage'])).hubModules);
    expect(k, contains('news'));
    expect(k, isNot(contains('announcements')));
  });

  test('staff and admins end on More', () {
    expect(mobileNav(user('Staff', ['requests.manage'])).hub, Modules.more);
    expect(mobileNav(user('Admin')).tabs.last, Modules.more);
    expect(keys(mobileNav(user('Admin')).tabs), ['home', 'approvals', 'storage', 'notifications', 'more']);
    expect(keys(mobileNav(user('Admin')).hubModules), containsAll(['requests', 'recipients', 'request-history']));
  });

  test('staff can open mobile Reports only when Reports module access is assigned', () {
    final withoutReports = mobileNav(user('Staff', ['requests.manage']));
    final withReports = mobileNav(user('Staff', ['reports', 'reports:view']));
    expect(Modules.reports.platform, ModulePlatform.both);
    expect(withoutReports.hubModules, isNot(contains(Modules.reports)));
    expect(withReports.hubModules, contains(Modules.reports));
  });

  test('general staff get Recipients and Requests tabs (UI-5b)', () {
    expect(keys(mobileNav(user('Staff', ['requests.manage', 'recipients.manage'])).tabs), ['home', 'recipients', 'requests', 'notifications', 'more']);
  });

  test('only admins get Approvals, and never on the website', () {
    expect(keys(mobileNav(user('Staff', ['requests.manage', 'recipients.manage'])).tabs), isNot(contains('approvals')));
    expect(Modules.forPlatform(ModulePlatform.website), isNot(contains(Modules.approvals)));
  });

  test('specialized staff get their own modules as tabs', () {
    final nav = mobileNav(user('Staff', ['laboratory.manage']));
    expect(nav.tabs.first.key, 'home');
    expect(keys(nav.tabs), contains('laboratory')); // UI-5b-2: Lab records have a mobile screen
    expect(keys(nav.tabs), isNot(contains('requests')));
  });

  test('tabs never point at website-only pages', () {
    for (final u in everyone) {
      for (final m in mobileNav(u).tabs) {
        expect(m.platform, isNot(ModulePlatform.website), reason: '${u.role}: ${m.key}');
      }
    }
  });

  test('at most five tabs, hub last, nothing listed twice, everything allowed', () {
    for (final u in everyone) {
      final nav = mobileNav(u);
      expect(nav.tabs.length, lessThanOrEqualTo(maxTabs));
      expect(nav.tabs.last, nav.hub);
      final all = [...nav.tabs, ...nav.hubModules];
      expect(all.toSet().length, all.length, reason: u.role);
      expect(all.every((m) => m.visibleTo(u)), isTrue);
      expect(nav.hubModules, isNot(contains(Modules.profile)));
      expect(nav.hubModules, isNot(contains(Modules.more)));
    }
  });

  test('hub sections are never empty and Account comes last', () {
    for (final u in everyone) {
      final s = mobileNav(u).sections;
      expect(s.every((x) => x.modules.isNotEmpty), isTrue);
      expect(s.last.title, 'Account');
    }
  });

  test('every tab has a short label', () {
    for (final u in everyone) {
      for (final m in mobileNav(u).tabs) {
        expect(mobileTabLabels[m.key], isNotNull, reason: m.key);
      }
    }
  });

  test('the website never shows the mobile hubs', () {
    expect(Modules.forPlatform(ModulePlatform.website), isNot(contains(Modules.profile)));
    expect(Modules.forPlatform(ModulePlatform.website), isNot(contains(Modules.more)));
  });
}
