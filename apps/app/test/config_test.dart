import 'package:edtech_app/config.dart';
import 'package:edtech_app/services/offline_client.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('API base URL drops spaces and trailing slashes', () {
    expect(AppConfig.normalizeBaseUrl(' https://api.example.app/ '),
        'https://api.example.app');
    expect(AppConfig.normalizeBaseUrl('https://api.example.app//'),
        'https://api.example.app');
    expect(
        AppConfig.normalizeBaseUrl(AppConfig.liveApiUrl), AppConfig.liveApiUrl);
  });

  test('tests and debug runs use the local API, never the live one', () {
    expect(AppConfig.apiBaseUrl, AppConfig.localApiUrl);
  });

  test('the offline backend routes a doubled slash like a single one',
      () async {
    SharedPreferences.setMockInitialValues({});
    final client = OfflineClient();
    // Signed out: a known route answers 401, an unknown one 404.
    final doubled =
        await client.get(Uri.parse('https://x.app//api/v1/courses'));
    final single = await client.get(Uri.parse('https://x.app/api/v1/courses'));
    expect(doubled.statusCode, 401);
    expect(single.statusCode, 401);
  });
}
