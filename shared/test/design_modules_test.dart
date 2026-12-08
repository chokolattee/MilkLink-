import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

AppUser user(String role, [List<String> permissions = const []]) => AppUser.fromJson({
      '_id': 'u1',
      'fullName': 'Ana Santos',
      'username': 'asantos1234',
      'role': role,
      'accountStatus': 'Active',
      'permissions': permissions,
      'mustChangePassword': false,
      'activationRequired': false,
      'emailNotifications': {'enabled': false},
    });

void main() {
  group('breakpoints', () {
    test('map widths to window classes', () {
      expect(Breakpoints.of(360), WindowClass.compact);
      expect(Breakpoints.of(600), WindowClass.medium);
      expect(Breakpoints.of(1023), WindowClass.medium);
      expect(Breakpoints.of(1024), WindowClass.expanded);
      expect(Breakpoints.of(1440), WindowClass.large);
    });
  });

  group('status tones', () {
    test('success, error, info and pending meanings', () {
      expect(statusTone('Released'), StatusTone.success);
      expect(statusTone('Quarantine'), StatusTone.error);
      expect(statusTone('ReadyForRelease'), StatusTone.info);
      expect(statusTone('Submitted'), StatusTone.warning);
      expect(statusTone('SomethingNew'), StatusTone.warning);
    });
    test('labels split camel case', () {
      expect(statusLabel('WaitingForMilkAvailability'), 'Waiting For Milk Availability');
      expect(statusLabel('Saved on this device'), 'Saved on this device');
    });
  });

  group('module catalogue', () {
    test('keys and paths are unique', () {
      expect(Modules.all.map((m) => m.key).toSet().length, Modules.all.length);
      expect(Modules.all.map((m) => m.path).toSet().length, Modules.all.length);
    });
    test('location matching prefers the longest path', () {
      expect(Modules.forLocation('/app/storage-units'), Modules.storageUnits);
      expect(Modules.forLocation('/app/storage'), Modules.storage);
      expect(Modules.forLocation('/app/requests/abc'), Modules.requests);
      expect(Modules.forLocation('/app/applications/donor/1'), Modules.donorApplications);
      expect(Modules.forLocation('/nowhere'), isNull);
    });
    test('donors never see staff modules', () {
      final d = user('Donor');
      expect(Modules.myDonations.visibleTo(d), isTrue);
      expect(Modules.requests.visibleTo(d), isFalse);
      expect(Modules.users.visibleTo(d), isFalse);
      expect(Modules.reports.visibleTo(d), isFalse);
    });
    test('platform-only modules stay on their platform', () {
      expect(Modules.forPlatform(ModulePlatform.website), isNot(contains(Modules.sync)));
      expect(Modules.forPlatform(ModulePlatform.mobile), isNot(contains(Modules.siteSettings)));
      expect(Modules.forPlatform(ModulePlatform.website), contains(Modules.siteSettings));
    });
    test('System Settings is for admins only', () {
      expect(Modules.siteSettings.visibleTo(user('Admin')), isTrue);
      expect(Modules.siteSettings.visibleTo(user('Staff', ['requests.manage'])), isFalse);
    });
    test('portal classification', () {
      expect(portalOf(user('Admin')), Portal.admin);
      expect(portalOf(user('SuperAdmin')), Portal.admin);
      expect(portalOf(user('Recipient')), Portal.recipient);
      expect(portalOf(user('Staff', ['requests.manage'])), Portal.staff);
      expect(portalOf(user('Staff', ['requests.manage', 'laboratory.manage'])), Portal.specializedStaff);
    });
  });
}
