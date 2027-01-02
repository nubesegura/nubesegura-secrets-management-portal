import 'package:material_ui/material_ui.dart';

import '../api/renewal_models.dart';
import '../l10n/app_localizations.dart';
import 'labels.dart';

/// A day that is typed or picked in a calendar. The days have no time zone.
class DayField extends StatelessWidget {
  const DayField({
    super.key,
    required this.controller,
    required this.focusNode,
    required this.label,
    required this.helper,
    required this.error,
    required this.first,
    required this.last,
    required this.today,
    required this.onChanged,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final FocusNode focusNode;
  final String label;
  final String helper;
  final String? error;

  /// The calendar offers the days from [first] to [last].
  final DateTime first;
  final DateTime last;

  /// The day of the server.
  final DateTime today;
  final VoidCallback onChanged;
  final VoidCallback? onSubmitted;

  Future<void> _pick(BuildContext context) async {
    // The calendar of the picker works with local days.
    DateTime local(DateTime day) => DateTime(day.year, day.month, day.day);
    final DateTime? typed = parseTypedDay(controller.text);
    final DateTime? picked = await showDatePicker(
      context: context,
      initialDate: local(
        typed != null && !typed.isBefore(first) && !typed.isAfter(last)
            ? typed
            : today,
      ),
      firstDate: local(first),
      lastDate: local(last),
      currentDate: local(today),
    );
    if (picked == null || !context.mounted) return;
    controller.text = formatDay(
      DateTime.utc(picked.year, picked.month, picked.day),
    );
    onChanged();
  }

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      focusNode: focusNode,
      keyboardType: TextInputType.datetime,
      decoration: InputDecoration(
        labelText: label,
        helperText: helper,
        helperMaxLines: 10,
        errorMaxLines: 4,
        errorText: error,
        border: const OutlineInputBorder(),
        suffixIcon: IconButton(
          tooltip: AppLocalizations.of(context).pickDate,
          icon: const Icon(Icons.calendar_today),
          onPressed: () => _pick(context),
        ),
      ),
      onChanged: (_) => onChanged(),
      onSubmitted: (_) => onSubmitted?.call(),
    );
  }
}
