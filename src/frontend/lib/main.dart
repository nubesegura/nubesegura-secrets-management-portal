import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'app/app.dart';
import 'config/app_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final http.Client client = http.Client();
  AppConfig? config;
  try {
    config = await loadConfig(client, Uri.base.resolve('/config.json'));
  } on Object {
    config = null;
  } finally {
    client.close();
  }
  runApp(PortalApp(config: config, onRetry: main));
}
