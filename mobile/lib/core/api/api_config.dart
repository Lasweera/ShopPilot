/// Where the app finds its server. Set when building, so nothing in the source has to be edited
/// for a release:
///
///   flutter build apk --release --dart-define=API_BASE_URL=https://api.example.com/api/v1
///
/// Without it the app talks to a server on this computer (the Android emulator reaches it after
/// `adb reverse tcp:3000 tcp:3000`).
class ApiConfig {
  // Not const only so a test can point it at a pretend server.
  /// Sent to the server, which can ask an app that is too old to update. Kept equal to pubspec.yaml by a test.
  static const appVersion = '0.3.0';

  static String baseUrl = const String.fromEnvironment('API_BASE_URL', defaultValue: 'http://localhost:3000/api/v1');

  /// True when this build is pointed at the development default.
  static bool get isDevelopmentServer => baseUrl.startsWith('http://localhost');
}
