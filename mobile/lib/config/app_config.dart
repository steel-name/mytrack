class AppConfig {
  static const String environment = String.fromEnvironment(
    'MYTRACK_ENV',
    defaultValue: 'production',
  );

  static const String _definedApiBaseUrl = String.fromEnvironment(
    'MYTRACK_API_BASE_URL',
    defaultValue: '',
  );

  static const String osrmBaseUrl = String.fromEnvironment(
    'MYTRACK_OSRM_BASE_URL',
    defaultValue: 'https://router.project-osrm.org',
  );

  static const String appVersion = '1.0.0';
  static const int defaultUpdateIntervalSeconds = 30;

  static bool get isDevelopment => environment.toLowerCase() == 'development';

  static String get apiBaseUrl {
    if (_definedApiBaseUrl.isNotEmpty) {
      return _definedApiBaseUrl.replaceAll(RegExp(r'/+$'), '');
    }
    if (isDevelopment) {
      // Standard Android emulator loopback for local Wrangler dev server
      return 'http://10.0.2.2:8787';
    }
    return 'https://mytrack-api.loktra.workers.dev';
  }
}
