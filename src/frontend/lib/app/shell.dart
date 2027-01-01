import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// Frame of a screen without a session: the title and the content.
class PlainShell extends StatelessWidget {
  const PlainShell({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Semantics(
          header: true,
          child: Text(AppLocalizations.of(context).appTitle),
        ),
      ),
      body: SafeArea(child: child),
    );
  }
}
