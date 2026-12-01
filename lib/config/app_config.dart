/// Build-time configuration (`--dart-define-from-file=config/vps.json` or `config/teszt.json`).
class AppConfig {
  AppConfig._();

  /// The fleet-admin-api, behind the web's `/backend` proxy.
  static const adminApiBaseUrl = String.fromEnvironment('ADMIN_API_BASE_URL', defaultValue: 'http://10.0.2.2:8080/backend');

  /// `teszt` in the test build: it talks to the test system and shows a "TESZT" ribbon.
  static const appEnv = String.fromEnvironment('APP_ENV');
  static bool get isTeszt => appEnv == 'teszt';

  /// Design preview build only (`preview.yml`, Flutter web): the session token may come from the
  /// page URL (`?token=`), so screens can be checked against the test system. Never set in app builds.
  static const preview = bool.fromEnvironment('PREVIEW');
}
