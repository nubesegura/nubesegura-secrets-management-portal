import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/history_browser.dart';
import '../api/models.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'labels.dart';

/// The longest text the server takes in a filter.
const int _maxText = 512;

/// The filters of the history, in a row or, when [stacked], one per line.
class HistoryFilterFields extends StatelessWidget {
  const HistoryFilterFields({
    super.key,
    required this.browser,
    required this.accounts,
    this.stacked = false,
  });

  final HistoryBrowser browser;
  final List<Account> accounts;
  final bool stacked;

  static const double _width = 220;

  /// A name and an ID on one line.
  static const double _accountWidth = 360;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final HistoryFilters f = browser.filters;
    final DateTime? from = f.from;
    final DateTime? to = f.to;
    final List<(String, RecordResult)> results = <(String, RecordResult)>[
      (l10n.resultChangedWord, RecordResult.changed),
      (l10n.resultFailedWord, RecordResult.failed),
      (l10n.resultRejectedWord, RecordResult.rejected),
      (l10n.resultUnknownWord, RecordResult.unknown),
    ];
    final List<Widget> fields = <Widget>[
      OutlinedButton.icon(
        icon: const Icon(Icons.date_range),
        label: Text(
          from == null || to == null
              ? l10n.dates
              : l10n.dateRange(formatDay(from), formatDay(to)),
        ),
        onPressed: () => _pickDates(context),
      ),
      _choice<String>(
        l10n.accountLabel,
        f.account,
        <(String, String)>[
          for (final Account a in accounts) (accountText(a), a.slug),
        ],
        l10n,
        (String? account) => browser.filter(
          HistoryFilters(
            from: f.from,
            to: f.to,
            account: account,
            secret: f.secret,
            person: f.person,
            result: f.result,
            type: f.type,
          ),
        ),
      ),
      _choice<RecordKind>(
        l10n.typeFilter,
        f.type,
        <(String, RecordKind)>[
          (l10n.typeChanges, RecordKind.change),
          (l10n.typeRenewals, RecordKind.renewal),
        ],
        l10n,
        (RecordKind? type) => browser.filter(
          HistoryFilters(
            from: f.from,
            to: f.to,
            account: f.account,
            secret: f.secret,
            person: f.person,
            // An edit has no result, so that filter would leave all out.
            result: type == RecordKind.renewal ? null : f.result,
            type: type,
          ),
        ),
      ),
      _choice<RecordResult>(
        l10n.resultFilter,
        f.result,
        results,
        l10n,
        (RecordResult? result) => browser.filter(
          HistoryFilters(
            from: f.from,
            to: f.to,
            account: f.account,
            secret: f.secret,
            person: f.person,
            result: result,
            type: f.type,
          ),
        ),
        enabled: f.type != RecordKind.renewal,
      ),
      _text(
        'secret filter',
        l10n.secretFilter,
        f.secret,
        (String text) => browser.type(secret: text),
      ),
      _text(
        'person filter',
        l10n.personFilter,
        f.person,
        (String text) => browser.type(person: text),
      ),
      if (f.active > 0)
        TextButton(onPressed: browser.clearFilters, child: Text(l10n.clear)),
    ];
    // Cleared filters draw the fields again.
    final Key key = ValueKey<int>(browser.cleared);
    return stacked
        ? Column(
            key: key,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              for (final Widget field in fields)
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.sm),
                  child: field,
                ),
            ],
          )
        : Wrap(
            key: key,
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: <Widget>[
              for (final Widget field in fields)
                field is ButtonStyleButton
                    ? field
                    : SizedBox(
                        width: field.key == ValueKey<String>(l10n.accountLabel)
                            ? _accountWidth
                            : _width,
                        child: field,
                      ),
            ],
          );
  }

  Widget _choice<T>(
    String label,
    T? value,
    List<(String, T)> options,
    AppLocalizations l10n,
    ValueChanged<T?> onChanged, {
    bool enabled = true,
  }) {
    return DropdownButtonFormField<T?>(
      key: ValueKey<String>(label),
      initialValue: value,
      isExpanded: true,
      isDense: false,
      itemHeight: null,
      selectedItemBuilder: (BuildContext context) => <Widget>[
        chosenText(l10n.allValues),
        for (final (String name, T _) in options) chosenText(name),
      ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: <DropdownMenuItem<T?>>[
        DropdownMenuItem<T?>(child: Text(l10n.allValues)),
        for (final (String name, T option) in options)
          DropdownMenuItem<T?>(value: option, child: Text(name)),
      ],
      onChanged: enabled ? onChanged : null,
    );
  }

  Widget _text(
    String id,
    String label,
    String value,
    ValueChanged<String> onChanged,
  ) {
    return TextFormField(
      key: ValueKey<String>(id),
      initialValue: value,
      inputFormatters: <TextInputFormatter>[
        LengthLimitingTextInputFormatter(_maxText),
      ],
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      onChanged: onChanged,
    );
  }

  Future<void> _pickDates(BuildContext context) async {
    final DateTime today = DateUtils.dateOnly(DateTime.now().toUtc());
    final HistoryFilters f = browser.filters;
    final DateTimeRange<DateTime>? range = await showDateRangePicker(
      context: context,
      // Records are kept one year.
      firstDate: DateTime(today.year - 1, today.month, today.day),
      lastDate: today,
      initialDateRange: f.from == null || f.to == null
          ? null
          : DateTimeRange<DateTime>(start: f.from!, end: f.to!),
    );
    if (range == null) return;
    // Other filters may have changed while the calendar was open.
    final HistoryFilters now = browser.filters;
    browser.filter(
      HistoryFilters(
        from: range.start,
        to: range.end,
        account: now.account,
        secret: now.secret,
        person: now.person,
        result: now.result,
        type: now.type,
      ),
    );
  }
}
