import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';

/// True when the person agrees to lose what is written.
Future<bool> confirmLeave(BuildContext context, {String? title}) async {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final bool? leave = await showDialog<bool>(
    context: context,
    builder: (BuildContext context) => AlertDialog(
      title: Text(title ?? l10n.leaveTitle),
      actions: <Widget>[
        TextButton(
          autofocus: true,
          onPressed: () => Navigator.of(context).pop(false),
          child: Text(l10n.stay),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: Text(l10n.leave),
        ),
      ],
    ),
  );
  return leave ?? false;
}
