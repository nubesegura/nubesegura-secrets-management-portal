import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:secrets_portal/config/app_config.dart';

Future<AppConfig> load(String body, [int status = 200]) => loadConfig(
  MockClient((_) async => http.Response(body, status)),
  Uri.parse('https://portal.example/config.json'),
);

String config(String domain, String clientId) =>
    '{"login_domain": "$domain", "client_id": "$clientId", "mode": "none"}';

void main() {
  test('the app client opens the portal', () async {
    expect((await load(config('', ''))).isClosed, isTrue);

    final AppConfig open = await load(
      config('demo.auth.us-east-2.amazoncognito.com', 'example-id'),
    );
    expect(open.isClosed, isFalse);
    expect(
      open.loginBase,
      Uri.parse('https://demo.auth.us-east-2.amazoncognito.com'),
    );
  });

  test('a configuration that cannot be used is refused', () async {
    for (final Future<AppConfig> answer in <Future<AppConfig>>[
      load(config('login.example', ''), 404),
      load('{}'),
      load(
        config('http://demo.auth.us-east-2.amazoncognito.com', 'example-id'),
      ),
      load(config('login.example', 'example-id')),
    ]) {
      await expectLater(answer, throwsFormatException);
    }
  });
}
