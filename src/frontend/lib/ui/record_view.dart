import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../api/renewal_models.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'labels.dart';

/// The result with its icon and word, so color is not needed to read it.
class ResultMark extends StatelessWidget {
  const ResultMark(this.result, {super.key});

  final RecordResult result;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    final StatusColors status = theme.extension<StatusColors>()!;
    final (IconData icon, Color color, String word) = switch (result) {
      RecordResult.changed => (
        Icons.check_circle_outline,
        status.success,
        l10n.resultChangedWord,
      ),
      RecordResult.failed => (
        Icons.cancel_outlined,
        theme.colorScheme.error,
        l10n.resultFailedWord,
      ),
      RecordResult.rejected => (
        Icons.block,
        theme.colorScheme.error,
        l10n.resultRejectedWord,
      ),
      RecordResult.unknown => (
        Icons.help_outline,
        status.warning,
        l10n.resultUnknownWord,
      ),
    };
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, color: color, size: 20),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(word, style: TextStyle(color: color)),
        ),
      ],
    );
  }
}

/// What an edit of the register did, with its icon.
class EditMark extends StatelessWidget {
  const EditMark(this.action, {super.key});

  final String? action;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        const Icon(Icons.event_outlined, size: 20),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(switch (EditAction.values.asNameMap()[action]) {
            EditAction.register => l10n.renewalRegistered,
            EditAction.edit => l10n.renewalEdited,
            EditAction.renew => l10n.renewalRenewed,
            EditAction.remove => l10n.renewalRemoved,
            null => action?.replaceAll(_direction, '') ?? l10n.renewalOther,
          }),
        ),
      ],
    );
  }
}

/// Before and after, or the one of them that exists.
String? beforeAndAfter(AppLocalizations l10n, String? before, String? after) =>
    before != null && after != null && before != after
    ? l10n.dateRange(before, after)
    : after ?? before;

/// The next dates of an edit.
String? editDates(AppLocalizations l10n, HistoryRecord r) => beforeAndAfter(
  l10n,
  r.dateBefore == null ? null : formatDay(r.dateBefore!),
  r.dateAfter == null ? null : formatDay(r.dateAfter!),
);

/// Characters that reorder what is read without being seen.
final RegExp _direction = RegExp(
  '[\u061C\u200E\u200F\u202A-\u202E\u2066-\u2069]',
);

/// Why, told about another person.
String? recordCause(AppLocalizations l10n, String? cause) => switch (cause) {
  null => null,
  'not_allowed' => l10n.recordNotAllowed,
  'access_not_verified' => l10n.recordAccessNotVerified,
  'key_changed' => l10n.recordKeyChanged,
  'changed_meanwhile' => l10n.recordChangedMeanwhile,
  'repeated_id' => l10n.recordRepeatedId,
  'key_not_found' => l10n.recordKeyNotFound,
  'not_confirmed' => l10n.causeNotConfirmed,
  'in_progress' => l10n.causeInProgress,
  'result_not_recorded' => l10n.causeResultNotRecorded,
  _ => causeText(l10n, cause) ?? l10n.causeOther(cause),
};

/// Everything the history knows of one attempt or edit.
class RecordView extends StatelessWidget {
  const RecordView({
    super.key,
    required this.record,
    required this.accounts,
    this.onClose,
  });

  final HistoryRecord record;
  final List<Account> accounts;

  /// Given in the side panel; the full page has the back button.
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String account =
        accountTextOf(accounts, record.account) ?? l10n.notRead;
    final Environment? environment = record.practice
        ? Environment.practice
        : record.environment;
    final String? cause = recordCause(l10n, record.cause);
    final String way = switch (record.way) {
      'text' => l10n.wayText,
      'json' => l10n.wayJson,
      'key' => l10n.oneKeyOf(record.keyName ?? l10n.notRead),
      _ => l10n.notRead,
    };
    final bool edit = record.kind == RecordKind.renewal;
    final String? reason = record.reason?.replaceAll(_direction, '');
    return ListView(
      padding: const EdgeInsets.all(AppSpacing.md),
      children: <Widget>[
        if (onClose != null)
          Row(
            children: <Widget>[
              Expanded(
                child: Semantics(
                  header: true,
                  child: Text(
                    l10n.recordTitle,
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
              IconButton(
                tooltip: l10n.close,
                icon: const Icon(Icons.close),
                onPressed: onClose,
              ),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: edit ? EditMark(record.action) : ResultMark(record.result),
        ),
        if (cause != null) _gap(Text(cause)),
        _gap(Text(formatTime(record.time))),
        _field(context, l10n.recordPerson, record.userName),
        _field(context, l10n.accountLabel, account),
        if (environment != null) _gap(environmentMark(context, environment)),
        _field(context, l10n.reviewSecret, record.secret ?? l10n.notRead),
        if (edit) ...<Widget>[
          if (beforeAndAfter(
                l10n,
                record.periodBefore == null
                    ? null
                    : l10n.everyDays(record.periodBefore!),
                record.periodAfter == null
                    ? null
                    : l10n.everyDays(record.periodAfter!),
              )
              case final String periods)
            _field(context, l10n.recordPeriod, periods),
          if (editDates(l10n, record) case final String dates)
            _field(context, l10n.nextDate, dates),
          // Registering asks for no reason.
          if (reason != null) _field(context, l10n.reason, reason),
        ] else ...<Widget>[
          _field(context, l10n.reviewWay, way),
          _field(context, l10n.reason, reason ?? l10n.notRead),
          if (record.nextDate case final DateTime next)
            _field(context, l10n.nextRenewalField, formatDay(next)),
          _gap(switch (record.notice) {
            Notice.sent => MarkLine(l10n.noticeSent, icon: Icons.mail_outline),
            Notice.failed => MarkLine.warning(context, l10n.noticeNotSent),
            Notice.notConfirmed => MarkLine.warning(
              context,
              l10n.noticeNotConfirmed,
            ),
          }),
        ],
        _field(context, l10n.recordNumber, record.changeId),
      ],
    );
  }

  Widget _gap(Widget child) => Padding(
    padding: const EdgeInsets.only(top: AppSpacing.sm),
    child: child,
  );

  Widget _field(BuildContext context, String name, String value) => _gap(
    Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(name, style: Theme.of(context).textTheme.labelMedium),
        Text(value),
      ],
    ),
  );
}
