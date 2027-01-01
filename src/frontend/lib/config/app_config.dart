import 'dart:convert';

import 'package:http/http.dart' as http;

/// Reads `config.json` from the site.
Future<AppConfig> loadConfig(http.Client client, Uri url) async {
  final http.Response response = await client
      .get(url)
      .timeout(const Duration(seconds: 15));
  if (response.statusCode != 200) {
    throw const FormatException('no configuration');
  }
  return AppConfig.parse(response.body);
}

/// Public settings written by the deployment to `config.json`.
class AppConfig {
  const AppConfig({required this.loginBase, required this.clientId});

  /// The portal before the login is connected: there is no app client.
  const AppConfig.closed() : loginBase = null, clientId = '';

  /// Reads `config.json`. An empty `client_id` means that the portal is closed.
  factory AppConfig.parse(String body) {
    if (jsonDecode(body) case {
      'login_domain': final String domain,
      'client_id': final String clientId,
    }) {
      if (clientId.isEmpty) return const AppConfig.closed();
      final Uri base = Uri.parse(
        domain.contains('://') ? domain : 'https://$domain',
      );
      // The login is always on the domain of Cognito.
      if (base.scheme == 'https' && base.host.endsWith('.amazoncognito.com')) {
        return AppConfig(
          loginBase: Uri(scheme: 'https', host: base.host),
          clientId: clientId,
        );
      }
    }
    throw const FormatException('invalid configuration');
  }

  /// Null while the portal is closed.
  final Uri? loginBase;
  final String clientId;

  bool get isClosed => clientId.isEmpty;
}
