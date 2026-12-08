/// Build-time configuration. Override with:
///   flutter run --dart-define=API_BASE_URL=http://10.0.2.2:5000/api/v1
/// 10.0.2.2 reaches the host machine from the Android emulator.
class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://10.0.2.2:5000/api/v1',
  );
}
