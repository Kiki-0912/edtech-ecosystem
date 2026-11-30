import 'package:flutter/foundation.dart';

class AppConfig {
  /// The hosted API (Vercel). Release builds (the APK, the web sites) use it
  /// unless `--dart-define=API_BASE_URL=...` says otherwise.
  static const String liveApiUrl = 'https://edutech-ecosystem-api.vercel.app';

  /// The local dev API (`npm run dev:api`), used by debug runs and tests.
  /// 127.0.0.1 rather than localhost: on some Linux setups `localhost`
  /// resolves to ::1 first while the API binds IPv4 0.0.0.0 only.
  static const String localApiUrl = 'http://127.0.0.1:4000';

  static const String _definedApiUrl = String.fromEnvironment('API_BASE_URL');

  /// API base URL without a trailing slash: `API_BASE_URL` if given, else
  /// [liveApiUrl] in release builds and [localApiUrl] in debug and tests.
  static final String apiBaseUrl = normalizeBaseUrl(
    _definedApiUrl.isNotEmpty
        ? _definedApiUrl
        : (kReleaseMode ? liveApiUrl : localApiUrl),
  );

  /// Trims spaces and trailing slashes: `https://x.app/` would otherwise
  /// make every request path start with `//` and miss every route.
  static String normalizeBaseUrl(String url) =>
      url.trim().replaceFirst(RegExp(r'/+$'), '');

  /// When true the app uses the bundled, persistent on-device demo store
  /// instead of calling the API. This makes the APK fully usable without a
  /// hosted backend. Set `--dart-define=OFFLINE_MODE=false` to use the API.
  /// On Netlify, set the `OFFLINE_MODE` build environment variable to `false`.
  static const bool offlineMode = bool.fromEnvironment(
    'OFFLINE_MODE',
    defaultValue: true,
  );

  /// Offers "Sign in with a code" (SMS) against the real API. Off by default:
  /// the API has no SMS provider, so online codes are only logged when it runs
  /// with `SMS_DEV_ECHO=true`. Enable with `--dart-define=SMS_SIGN_IN=true`
  /// once codes can actually reach users. The offline build always offers it.
  static const bool smsSignIn = bool.fromEnvironment(
    'SMS_SIGN_IN',
    defaultValue: false,
  );
}
