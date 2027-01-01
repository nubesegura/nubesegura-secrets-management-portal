import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'api/api_client.dart';
import 'app/app.dart';
import 'app/clipboard_block.dart';
import 'app/unload_guard.dart';
import 'config/app_config.dart';
import 'crypto/web_envelope.dart';
import 'session/session.dart';
import 'session/web_browser.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final WebBrowser browser = WebBrowser();
  final http.Client client = http.Client();
  final AppConfig config;
  try {
    config = await loadConfig(
      client,
      Uri.parse('${browser.location.origin}/config.json'),
    );
    // Blocked session storage fails here and not in the middle of the login.
    if (!config.isClosed) browser.readPending();
  } on Object {
    runApp(PlainApp.unavailable(onRetry: browser.reload));
    return;
  }
  if (config.isClosed) {
    runApp(const PlainApp.closed());
    return;
  }
  final Session session = Session(
    config: config,
    browser: browser,
    client: client,
  );
  runApp(
    PortalApp(
      session: session,
      api: ApiClient(session: session, client: client),
      seal: sealChange,
      clipboard: blockClipboard,
      guard: askBeforeUnload,
    ),
  );
  await session.start();
}
