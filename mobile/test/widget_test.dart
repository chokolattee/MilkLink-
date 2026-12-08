import 'package:flutter_test/flutter_test.dart';
import 'package:milklink_mobile/core/config/app_config.dart';

void main() {
  test('API base URL points at the versioned API', () {
    expect(AppConfig.apiBaseUrl, endsWith('/api/v1'));
  });
}
