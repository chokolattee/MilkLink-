import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_shared/milklink_shared.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const oid = '65f123456789abcdef123456';

  test('ObjectIds in record URLs become handles and map back', () {
    final masked = maskRecordIds(Uri.parse('/app/donors/$oid'))!;
    expect(masked, isNot(contains(oid)));
    final handle = Uri.parse(masked).pathSegments.last;
    expect(handle, matches(RegExp(r'^[A-Za-z0-9_-]{22}$')));
    expect(PageParams.unmasked({'id': handle}, const {})['id'], oid);
    // Same id, same handle; an already-masked URL needs no change.
    expect(maskRecordIds(Uri.parse('/app/donors/$oid')), masked);
    expect(maskRecordIds(Uri.parse(masked)), isNull);
  });

  test('?id= is masked too', () {
    final masked = maskRecordIds(Uri.parse('/app/my-donations/history?id=$oid'))!;
    expect(masked, isNot(contains(oid)));
    expect(PageParams.unmasked(const {}, Uri.parse(masked).queryParameters)['id'], oid);
  });

  test('a handle this session never issued opens the list page', () {
    expect(maskRecordIds(Uri.parse('/app/requests/AAAAAAAAAAAAAAAAAAAAAA')), '/app/requests');
  });

  test('content refs pass through unchanged', () {
    expect(maskRecordIds(Uri.parse('/app/news/events/AAAAAAAAAAAAAAAAAAAAAA')), isNull);
    expect(contentDetailPath('events', {'_id': oid, 'ref': 'r' * 22}), '/app/news/events/${'r' * 22}');
  });

  test('public and non-app URLs are left alone', () {
    expect(maskRecordIds(Uri.parse('/')), isNull);
    expect(maskRecordIds(Uri.parse('/app/donors')), isNull);
  });
}
