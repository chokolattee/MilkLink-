/// Build-time configuration. Override with:
///   flutter run -d chrome --dart-define=API_BASE_URL=http://localhost:5000/api/v1
class AppConfig {
  AppConfig._();

  static const String apiBaseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'http://localhost:5000/api/v1',
  );
}
