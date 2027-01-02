import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../crypto/envelope.dart';
import '../l10n/app_localizations.dart';
import 'edit_dialog.dart';

/// Asks before an entry is removed.
class RemoveDialog extends StatelessWidget {
  const RemoveDialog({
    super.key,
    required this.browser,
    required this.entry,
    required this.address,
  });

  final RenewalsBrowser browser;
  final RenewalEntry entry;
  final GoRouteInformationProvider address;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return EditDialog(
      browser: browser,
      address: address,
      title: entry.name,
      confirm: l10n.remove,
      destructive: true,
      above: <Widget>[Text(l10n.removeQuestion)],
      edit: (String reason) => RenewalEdit(
        editId: newChangeId(),
        action: EditAction.remove,
        account: entry.account,
        secret: entry.secret,
        version: entry.version,
        reason: reason,
      ),
    );
  }
}
