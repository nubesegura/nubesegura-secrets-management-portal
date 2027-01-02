import 'package:material_ui/material_ui.dart';

import '../api/change_rules.dart';
import '../l10n/app_localizations.dart';

bool isEditReasonValid(String reason) =>
    isReasonValid(reason) && isWellFormed(reason);

/// The reason of an edit, with the warning that it must not hold a value.
class ReasonField extends StatelessWidget {
  const ReasonField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.checked,
    required this.onChanged,
  });

  final TextEditingController controller;
  final FocusNode focusNode;

  /// A save was asked, so the error is shown.
  final bool checked;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return TextField(
      key: const ValueKey<String>('reason'),
      controller: controller,
      focusNode: focusNode,
      minLines: 2,
      maxLines: 4,
      decoration: InputDecoration(
        labelText: l10n.reason,
        alignLabelWithHint: true,
        border: const OutlineInputBorder(),
        helperText: l10n.editReasonHelp,
        helperMaxLines: 4,
        errorMaxLines: 4,
        errorText: !checked
            ? null
            : !isReasonValid(controller.text)
            ? l10n.enterReason
            : isWellFormed(controller.text)
            ? null
            : l10n.brokenText,
      ),
      onChanged: onChanged,
    );
  }
}
