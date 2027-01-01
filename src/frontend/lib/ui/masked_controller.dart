import 'package:material_ui/material_ui.dart';

/// Draws what is written as dots while [hidden]. The field stays a plain text
/// field, also with several lines, so no browser offers to save a password.
class MaskedController extends TextEditingController {
  static final RegExp _visible = RegExp('[^\n]');

  bool _hidden = true;

  bool get hidden => _hidden;

  set hidden(bool value) {
    _hidden = value;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    // One dot for each code unit keeps the place of the cursor.
    return hidden
        ? TextSpan(style: style, text: text.replaceAll(_visible, '\u2022'))
        : super.buildTextSpan(
            context: context,
            style: style,
            withComposing: withComposing,
          );
  }
}
