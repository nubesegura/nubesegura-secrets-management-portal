import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../app/paths.dart';
import '../l10n/app_localizations.dart';
import '../session/session.dart';
import 'labels.dart';
import 'reason_field.dart';

/// A question about the open entry that asks for a reason and saves an edit.
/// It stays open while nothing was saved and can be tried again; otherwise it
/// closes with the outcome.
class EditDialog extends StatefulWidget {
  const EditDialog({
    super.key,
    required this.browser,
    required this.address,
    required this.title,
    required this.confirm,
    required this.edit,
    this.above = const <Widget>[],
    this.below = const <Widget>[],
    this.wrongAbove,
    this.refusal = editRefusalText,
    this.destructive = false,
  });

  final RenewalsBrowser browser;

  /// The address of the page under the dialog, which the browser can change.
  final GoRouteInformationProvider address;
  final String title;

  /// The label of the button that saves.
  final String confirm;

  /// What is sent with this reason.
  final RenewalEdit Function(String reason) edit;

  /// What the question shows before and after the reason.
  final List<Widget> above;
  final List<Widget> below;

  /// The field of [above] that is wrong, or null.
  final FocusNode? Function()? wrongAbove;

  /// Why an edit was not saved.
  final String Function(AppLocalizations l10n, String? code) refusal;
  final bool destructive;

  @override
  State<EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<EditDialog> {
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

  Future<void> _save() async {
    // A second press before the next frame sends nothing.
    if (_sending) return;
    final AppLocalizations l10n = AppLocalizations.of(context);
    setState(() => _checked = true);
    final FocusNode? wrong =
        widget.wrongAbove?.call() ??
        (isEditReasonValid(_reason.text) ? null : _focus);
    if (wrong != null) {
      wrong.requestFocus();
      return;
    }
    setState(() {
      _sending = true;
      _refusal = null;
    });
    final EditOutcome outcome;
    try {
      outcome = await widget.browser.send(widget.edit(_reason.text));
    } on SessionEnded {
      return;
    }
    if (!mounted) return;
    if (outcome case EditNotSaved(:final String? code, checkAccess: false)
        when code != 'changed_meanwhile') {
      setState(() {
        _sending = false;
        _refusal = widget.refusal(l10n, code);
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
        title: Text(widget.title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            ...widget.above,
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
            ...widget.below,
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
            style: widget.destructive
                ? FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  )
                : null,
            onPressed: _sending ? null : _save,
            child: Text(widget.confirm),
          ),
        ],
      ),
    );
  }
}
