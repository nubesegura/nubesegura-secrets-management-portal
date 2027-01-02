import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../api/age.dart';
import '../api/api_client.dart';
import '../api/models.dart';
import '../api/renewal_models.dart';
import '../api/renewals_browser.dart';
import '../app/app_theme.dart';
import '../l10n/app_localizations.dart';
import 'message_view.dart';

String formatDay(DateTime time) => DateFormat('d MMM y').format(time.toUtc());

String formatTime(DateTime time) =>
    '${DateFormat('d MMM y HH:mm').format(time.toUtc())} UTC';

/// How every screen names an account.
String accountText(Account account) =>
    account.id == null ? account.name : '${account.name} - ${account.id}';

/// The account of a record. One that is not connected any more is known only
/// by its slug; null when the record names none.
String? accountTextOf(List<Account> accounts, String? slug) =>
    accounts
        .where((Account a) => a.slug == slug)
        .map(accountText)
        .firstOrNull ??
    slug;

/// The chosen value of a dropdown that is not dense, as tall as its text.
Widget chosenText(String text) =>
    Align(alignment: AlignmentDirectional.centerStart, child: Text(text));

/// [date] followed by how long ago [then] was.
String dateWithAge(
  AppLocalizations l10n,
  String date,
  DateTime then,
  DateTime now,
) {
  final Age age = ageOf(then, now);
  return l10n.dateAge(date, switch (age.unit) {
    AgeUnit.minutes => l10n.ageMinutes(age.count),
    AgeUnit.hours => l10n.ageHours(age.count),
    AgeUnit.days => l10n.ageDays(age.count),
    AgeUnit.months => l10n.ageMonths(age.count),
    AgeUnit.years => l10n.ageYears(age.count),
  });
}

String whyNotText(AppLocalizations l10n, WhyNot why) => switch (why) {
  WhyNot.rotates => l10n.whyRotates,
  WhyNot.managed => l10n.whyManaged,
  WhyNot.replica => l10n.whyReplica,
};

/// Why an attempt did not change the secret; null for a code without a text.
String? causeText(AppLocalizations l10n, String? cause) => switch (cause) {
  'not_allowed' => l10n.causeNotAllowed,
  'access_not_verified' => l10n.accessNotVerifiedMessage,
  'bad_request' => l10n.causeBadRequest,
  'altered' => l10n.causeAltered,
  'key_changed' => l10n.causeKeyChanged,
  'secret_not_available' => l10n.secretNotAvailable,
  'not_changeable' => l10n.causeNotChangeable,
  'changed_meanwhile' => l10n.causeChangedMeanwhile,
  'key_not_found' => l10n.causeKeyNotFound,
  'key_not_text' => l10n.causeKeyNotText,
  'not_json_object' => l10n.causeNotJsonObject,
  'invalid_json' => l10n.causeInvalidJson,
  'reason_invalid' => l10n.enterReason,
  'empty_value' => l10n.causeEmptyValue,
  'too_large' => l10n.valueTooLarge,
  'repeated_id' => l10n.causeRepeatedId,
  'account_not_available' => l10n.accountNotAvailable,
  'encryption_key_denied' => l10n.causeEncryptionKeyDenied,
  'aws_error' => l10n.causeAwsError,
  'no_time' => l10n.causeNoTime,
  'internal_error' => l10n.unexpectedError,
  'not_recorded' => l10n.causeNotRecorded,
  'too_many_requests' => l10n.tooManyRequests,
  _ => null,
};

/// A request that failed, with the way to try it again.
class FailureView extends StatelessWidget {
  const FailureView({
    super.key,
    required this.failure,
    required this.onRetry,
    this.retryRefused = false,
  });

  /// Also offers to try again after a refusal of access.
  final bool retryRefused;

  final ApiFailure failure;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final String? reference = failure.reference;
    final String message = switch (failure.kind) {
      ApiFailureKind.forbidden => l10n.noGroupMessage,
      ApiFailureKind.tooManyRequests => l10n.tooManyRequests,
      ApiFailureKind.accessNotVerified => l10n.accessNotVerifiedMessage,
      ApiFailureKind.accountNotAvailable => l10n.accountNotAvailable,
      ApiFailureKind.secretNotAvailable => l10n.secretNotAvailable,
      ApiFailureKind.historyNotAvailable => l10n.historyNotAvailable,
      ApiFailureKind.renewalsNotAvailable => l10n.renewalsNotAvailable,
      ApiFailureKind.unexpected when reference != null =>
        l10n.unexpectedErrorReference(reference),
      ApiFailureKind.unexpected => l10n.unexpectedError,
    };
    final bool again =
        (retryRefused || failure.kind != ApiFailureKind.forbidden) &&
        failure.kind != ApiFailureKind.secretNotAvailable;
    return MessageView(
      icon: Icons.error_outline,
      message: message,
      primary: again ? MessageAction(l10n.tryAgain, onRetry) : null,
    );
  }
}

/// A line with an icon, for what must not rely on color alone.
class MarkLine extends StatelessWidget {
  const MarkLine(this.text, {super.key, required this.icon, this.color});

  /// A warning in its color.
  static Widget warning(BuildContext context, String text) => MarkLine(
    text,
    icon: Icons.warning_amber,
    color: Theme.of(context).extension<StatusColors>()!.warning,
  );

  final String text;
  final IconData icon;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: <Widget>[
        Icon(icon, color: color),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Text(text, style: TextStyle(color: color)),
        ),
      ],
    );
  }
}

/// The environment of an account, with its name when [name] is given.
Widget environmentMark(
  BuildContext context,
  Environment environment, {
  String? name,
}) {
  final AppLocalizations l10n = AppLocalizations.of(context);
  final String word = switch (environment) {
    Environment.development => l10n.development,
    Environment.production => l10n.production,
    Environment.practice => l10n.practice,
  };
  final String text = name == null ? word : '$name - $word';
  return environment == Environment.development
      ? MarkLine(text, icon: Icons.code)
      : MarkLine.warning(context, text);
}

/// Names an entry. The ID of an account that is not connected is not known.
String entryAccountText(List<Account> accounts, RenewalEntry entry) =>
    accounts
        .where((Account a) => a.slug == entry.account)
        .map(accountText)
        .firstOrNull ??
    entry.accountName;

String markText(AppLocalizations l10n, SecretMark mark) => switch (mark) {
  SecretMark.gone => l10n.markGone,
  SecretMark.rotates => l10n.markRotates,
  SecretMark.managed => l10n.markManaged,
  SecretMark.replica => l10n.markReplica,
  SecretMark.notConnected => l10n.markNotConnected,
  SecretMark.unchecked => l10n.markUnchecked,
};

/// How near the next date is, with words and an icon as well as color.
class DueLine extends StatelessWidget {
  const DueLine(this.daysLeft, {super.key});

  final int daysLeft;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context);
    final ThemeData theme = Theme.of(context);
    if (daysLeft < 0) {
      return MarkLine(
        l10n.overdueBy(-daysLeft),
        icon: Icons.error,
        color: theme.colorScheme.error,
      );
    }
    final String text = daysLeft == 0 ? l10n.dueToday : l10n.daysLeft(daysLeft);
    return daysLeft > DueFilter.fortnight.days!
        ? Text(text)
        : MarkLine(
            text,
            icon: Icons.schedule,
            color: theme.extension<StatusColors>()!.warning,
          );
  }
}

/// Why an edit was not saved.
String editRefusalText(AppLocalizations l10n, String? code) {
  if (code == 'already_registered') return l10n.alreadyRegistered;
  final String? cause = switch (code) {
    'no_access' => l10n.causeEditNotAllowed,
    'not_recorded' => l10n.causeEditNotRecorded,
    'date_invalid' => l10n.dateOutOfRange,
    _ => causeText(l10n, code),
  };
  return cause == null ? l10n.nothingSaved : l10n.nothingSavedBecause(cause);
}

/// An error, announced when it appears.
class ErrorLine extends StatelessWidget {
  const ErrorLine(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: MarkLine(
      text,
      icon: Icons.error_outline,
      color: Theme.of(context).colorScheme.error,
    ),
  );
}
