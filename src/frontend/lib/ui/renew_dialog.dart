import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../crypto/envelope.dart';
import '../l10n/app_localizations.dart';
import 'day_field.dart';
import 'edit_dialog.dart';
import 'labels.dart';

/// "Already renewed": the day of the renewal, from the start day of the entry
/// to today, and the next date that it gives.
class RenewDialog extends StatefulWidget {
  const RenewDialog({
    super.key,
    required this.browser,
    required this.entry,
    required this.address,
  });

  final RenewalsBrowser browser;
  final RenewalEntry entry;
  final GoRouteInformationProvider address;

  @override
  State<RenewDialog> createState() => _RenewDialogState();
}

class _RenewDialogState extends State<RenewDialog> {
  /// The day of the server, never the one of the computer.
  late final DateTime _today = widget.browser.data!.today;
  late final TextEditingController _day = TextEditingController(
    text: formatDay(_today),
  );
  final FocusNode _focus = FocusNode();
  bool _checked = false;

  @override
  void dispose() {
    _day.dispose();
    _focus.dispose();
    super.dispose();
  }

  DateTime? get _validDay {
    final DateTime? day = parseTypedDay(_day.text);
    if (day == null ||
        day.isBefore(widget.entry.startDay) ||
        day.isAfter(_today)) {
      return null;
    }
    return day;
  }

  String _outOfRange(AppLocalizations l10n) =>
      l10n.renewedOnOutOfRange(formatDay(widget.entry.startDay));

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final RenewalEntry entry = widget.entry;
    final DateTime? day = _validDay;
    const SizedBox gap = SizedBox(height: AppSpacing.sm);
    return EditDialog(
      browser: widget.browser,
      address: widget.address,
      title: l10n.alreadyRenewedTitle,
      confirm: l10n.save,
      wrongAbove: () {
        setState(() => _checked = true);
        return _validDay == null ? _focus : null;
      },
      refusal: (AppLocalizations l10n, String? code) => code == 'date_invalid'
          ? l10n.nothingSavedBecause(_outOfRange(l10n))
          : editRefusalText(l10n, code),
      above: <Widget>[
        Text(entry.name, style: Theme.of(context).textTheme.titleMedium),
        gap,
        environmentMark(context, entry.environment),
        const SizedBox(height: AppSpacing.md),
        KeyedSubtree(
          key: const ValueKey<String>('renewed on'),
          child: DayField(
            controller: _day,
            focusNode: _focus,
            label: l10n.renewedOn,
            helper: l10n.renewedOnHelp,
            error: !_checked || day != null
                ? null
                : parseTypedDay(_day.text) == null
                ? l10n.dateNotRead
                : _outOfRange(l10n),
            first: entry.startDay,
            last: _today,
            today: _today,
            // A wrong day is said as soon as it is written.
            onChanged: () => setState(() => _checked = true),
          ),
        ),
      ],
      below: <Widget>[
        if (day != null) ...<Widget>[
          const SizedBox(height: AppSpacing.md),
          Semantics(
            liveRegion: true,
            child: Text(
              l10n.resultingDate(
                formatDay(day.add(Duration(days: entry.periodDays))),
              ),
            ),
          ),
        ],
      ],
      edit: (String reason) => RenewalEdit(
        editId: newChangeId(),
        action: EditAction.renew,
        account: entry.account,
        secret: entry.secret,
        version: entry.version,
        renewedOn: day,
        reason: reason,
      ),
    );
  }
}
