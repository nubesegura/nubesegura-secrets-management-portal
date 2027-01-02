import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../app/paths.dart';
import '../crypto/envelope.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import 'labels.dart';
import 'reason_field.dart';

/// Asks before an entry is removed. It stays open while nothing was saved and
/// can be tried again; otherwise it closes with the outcome.
class RemoveDialog extends StatefulWidget {
  const RemoveDialog({
    super.key,
    required this.browser,
    required this.entry,
    required this.address,
  });

  final RenewalsBrowser browser;
  final RenewalEntry entry;

  /// The address of the page under the dialog, which the browser can change.
  final GoRouteInformationProvider address;

  @override
  State<RemoveDialog> createState() => _RemoveDialogState();
}

class _RemoveDialogState extends State<RemoveDialog> {
  final TextEditingController _reason = TextEditingController();
  final FocusNode _focus = FocusNode();
  bool _checked = false;
  bool _sending = false;
  String? _refusal;

  @override
  void initState() {
    super.initState();
    widget.address.addListener(_left);
  }

  /// "Back" in the browser leaves the entry, and the question with it.
  void _left() {
    if (_sending || widget.address.value.uri.path == renewalEntryPath) return;
    widget.address.removeListener(_left);
    Navigator.of(context).removeRoute(ModalRoute.of(context)!);
  }

  @override
  void dispose() {
    widget.address.removeListener(_left);
    widget.browser.written(false);
    _reason.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _remove() async {
    // A second press before the next frame sends nothing.
    if (_sending) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() => _checked = true);
    if (!isEditReasonValid(_reason.text)) {
      _focus.requestFocus();
      return;
    }
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final EditOutcome outcome;
    try {
      outcome = await widget.browser.send(
        RenewalEdit(
          editId: newChangeId(),
          action: EditAction.remove,
          account: widget.entry.account,
          secret: widget.entry.secret,
          version: widget.entry.version,
          reason: _reason.text,
        ),
      );
    } on SessionEnded {
      return;
    }
    if (!mounted) return;
    if (outcome case EditNotSaved(:final String? code, checkAccess: false)
        when code != 'changed_meanwhile') {
      setState(() {
        _sending = false;
        _refusal = editRefusalText(l10n, code);
      });
      return;
    }
    Navigator.of(context).pop(outcome);
  }

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    return PopScope<EditOutcome>(
      canPop: !_sending,
      child: AlertDialog(
        scrollable: true,
        title: Text(widget.entry.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.removeQuestion),
            const SizedBox(height: AppSpacing.md),
            ReasonField(
              controller: _reason,
              focusNode: _focus,
              checked: _checked,
              onChanged: (String text) {
                widget.browser.written(text.isNotEmpty);
                setState(() {});
              },
            ),
            if (_refusal case final String refusal) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              ErrorLine(refusal),
            ],
            if (_sending) ...<Widget>[
              const SizedBox(height: AppSpacing.md),
              LinearProgressIndicator(semanticsLabel: l10n.saving),
            ],
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: _sending ? null : () => Navigator.of(context).pop(),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: theme.colorScheme.error,
              foregroundColor: theme.colorScheme.onError,
            ),
            onPressed: _sending ? null : _remove,
            child: Text(l10n.remove),
          ),
        ],
      ),
    );
  }
}
