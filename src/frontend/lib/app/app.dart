import 'package:material_ui/material_ui.dart';

import '../config/app_config.dart';
import '../l10n/app_localizations.dart';
import '../ui/message_view.dart';
import 'app_theme.dart';
import 'shell.dart';

/// The portal. Without an app client it only says that it is closed.
class PortalApp extends StatelessWidget {
  const PortalApp({
    super.key,
    required this.config,
    required this.onRetry,
    this.themeMode = ThemeMode.system,
  });

  /// Null when `config.json` could not be read.
  final AppConfig? config;
  final VoidCallback onRetry;
  final ThemeMode themeMode;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      onGenerateTitle: (BuildContext context) =>
          AppLocalizations.of(context).appTitle,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
      themeMode: themeMode,
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      // Without a navigator the app never rewrites the address.
      builder: (BuildContext context, _) {
        final AppLocalizations l10n = AppLocalizations.of(context);
        // This version has no login: an open portal is an error too.
        return PlainShell(
          child: config?.isClosed ?? false
              ? MessageView(
                  icon: Icons.lock_outline,
                  message: l10n.closedMessage,
                )
              : MessageView(
                  icon: Icons.error_outline,
                  message: l10n.unexpectedError,
                  primary: MessageAction(l10n.tryAgain, onRetry),
                ),
        );
      },
    );
  }
}
