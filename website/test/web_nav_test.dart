import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';
import 'package:milklink_website/navigation/web_nav.dart';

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

List<String> titles(List<NavGroup> g) => g.map((e) => e.title).toList();
Iterable<String> keys(List<NavGroup> g) => g.expand((e) => e.modules).map((m) => m.key);

void main() {
  test('donor sidebar is grouped and has no staff modules', () {
    final nav = webNav(user('Donor'));
    expect(titles(nav), ['Overview', 'My Record', 'Donations', 'Information', 'Account']);
    expect(keys(nav), isNot(contains('requests')));
  });

  test('offline sync is not in the website sidebar', () {
    for (final u in [user('Donor'), user('Recipient'), user('Admin')]) {
      expect(keys(webNav(u)), isNot(contains('sync')));
    }
  });

  test('general staff do not see specialized groups', () {
    final nav = webNav(user('Staff', ['requests.manage', 'recipients.manage']));
    expect(titles(nav), containsAll(['Overview', 'Recipients', 'Requests']));
    expect(titles(nav), isNot(contains('Laboratory and Processing')));
    expect(titles(nav), isNot(contains('Collection')));
  });

  test('laboratory staff see the processing group', () {
    expect(titles(webNav(user('Staff', ['laboratory.manage']))), contains('Laboratory and Processing'));
  });

  test('admin gets the full management groups', () {
    expect(titles(webNav(user('Admin'))), ['Overview', 'People', 'Operations', 'Distribution', 'Facilities', 'Content', 'System']);
  });

  test('no group is empty and no module appears twice', () {
    for (final u in [user('Donor'), user('Recipient'), user('Staff', ['delivery.manage']), user('Admin')]) {
      final nav = webNav(u);
      expect(nav.every((g) => g.modules.isNotEmpty), isTrue);
      final all = keys(nav).toList();
      expect(all.toSet().length, all.length);
    }
  });

  test('breadcrumb group lookup', () {
    final nav = webNav(user('Admin'));
    expect(groupOf(nav, Modules.users), 'People');
    expect(groupOf(nav, null), isNull);
  });
}
