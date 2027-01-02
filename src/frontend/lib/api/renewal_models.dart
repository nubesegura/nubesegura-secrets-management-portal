import 'package:intl/intl.dart';

import 'models.dart';

/// The periods that can be chosen, in days.
const List<int> renewalPeriods = <int>[30, 60, 90, 180, 365];

/// The furthest next date, in days from today.
const int maxDaysAhead = 730;

/// A day without a time, from `YYYY-MM-DD`.
DateTime parseDay(String text) => DateTime.parse('${text}T00:00:00Z');

String dayText(DateTime day) => day.toIso8601String().substring(0, 10);

/// A day as a person types it: `2027-04-02` or `2 Apr 2027`. Null when it is
/// not a day of the calendar.
DateTime? parseTypedDay(String text) {
  // The names of the months are read with a capital.
  final String typed = text.trim().toLowerCase().replaceFirstMapped(
    RegExp('[a-z]'),
    (Match m) => m[0]!.toUpperCase(),
  );
  for (final String pattern in <String>['y-MM-dd', 'd MMMM y', 'd MMM y']) {
    try {
      return DateFormat(pattern).parseStrict(typed, true);
    } on FormatException {
      continue;
    }
  }
  return null;
}

/// [start] plus [period], or [today] when that day has passed.
DateTime proposedDate(DateTime start, int period, {required DateTime today}) {
  final DateTime date = start.add(Duration(days: period));
  return date.isBefore(today) ? today : date;
}

bool isDateAllowed(DateTime date, DateTime today) =>
    !date.isBefore(today) &&
    !date.isAfter(today.add(const Duration(days: maxDaysAhead)));

/// Which entries are shown. Overdue ones are part of every choice.
enum DueFilter {
  all(null),
  month(30),
  fortnight(15);

  const DueFilter(this.days);

  final int? days;
}

class RenewalEntry {
  const RenewalEntry({
    required this.account,
    required this.accountName,
    required this.environment,
    required this.secret,
    required this.name,
    required this.periodDays,
    required this.nextDate,
    required this.daysLeft,
    required this.startDay,
    required this.version,
    required this.editedBy,
    required this.editedAt,
  });

  factory RenewalEntry.fromJson(Object? json) => switch (json) {
    {
      'account': final String account,
      'account_name': final String accountName,
      'environment': final String environment,
      'secret': final String secret,
      'name': final String name,
      'period_days': final int periodDays,
      'next_date': final String nextDate,
      'days_left': final int daysLeft,
      'start_day': final String startDay,
      'version': final String version,
      'edited_by': final String editedBy,
      'edited_at': final String editedAt,
    } =>
      RenewalEntry(
        account: account,
        accountName: accountName,
        environment:
            Environment.values.asNameMap()[environment] ??
            (throw const FormatException('invalid answer')),
        secret: secret,
        name: name,
        periodDays: periodDays,
        nextDate: parseDay(nextDate),
        daysLeft: daysLeft,
        startDay: parseDay(startDay),
        version: version,
        editedBy: editedBy,
        editedAt: DateTime.parse(editedAt),
      ),
    _ => throw const FormatException('invalid answer'),
  };

  /// The slug of the account.
  final String account;

  /// The only thing known of an account that is not connected any more.
  final String accountName;
  final Environment environment;

  /// The name with the suffix of AWS.
  final String secret;
  final String name;
  final int periodDays;
  final DateTime nextDate;

  /// Counted by the server; negative when overdue.
  final int daysLeft;
  final DateTime startDay;

  /// Sent with an edit, so that a newer entry is not overwritten.
  final String version;
  final String editedBy;
  final DateTime editedAt;

  bool get overdue => daysLeft < 0;

  /// The same for every version of the entry.
  String get key => '$account/$secret';
}

/// The answer of `GET /api/renewals`.
class RenewalList {
  const RenewalList(this.today, this.entries, {required this.complete});

  factory RenewalList.fromJson(Object? json) => switch (json) {
    {
      'today': final String today,
      'complete': final bool complete,
      'entries': final List<Object?> entries,
    } =>
      RenewalList(parseDay(today), <RenewalEntry>[
        for (final Object? e in entries) RenewalEntry.fromJson(e),
      ], complete: complete),
    _ => throw const FormatException('invalid answer'),
  };

  /// The day of the server.
  final DateTime today;
  final List<RenewalEntry> entries;
  final bool complete;
}

/// The entries of [filter] in the order of the server, the overdue ones first.
List<RenewalEntry> dueEntries(List<RenewalEntry> entries, DueFilter filter) {
  final int? limit = filter.days;
  return <RenewalEntry>[
    for (final RenewalEntry e in entries)
      if (e.overdue) e,
    for (final RenewalEntry e in entries)
      if (!e.overdue && (limit == null || e.daysLeft <= limit)) e,
  ];
}

/// What an edit of the register did.
enum EditAction { register, edit, renew, remove }

/// One request of `POST /api/renewals`. What an action does not take is null
/// and is not sent.
class RenewalEdit {
  const RenewalEdit({
    required this.editId,
    required this.action,
    required this.account,
    required this.secret,
    this.version,
    this.periodDays,
    this.nextDate,
    this.renewedOn,
    this.reason,
  });

  final String editId;
  final EditAction action;
  final String account;
  final String secret;
  final String? version;
  final int? periodDays;
  final DateTime? nextDate;
  final DateTime? renewedOn;
  final String? reason;

  RenewalEdit withId(String id) => RenewalEdit(
    editId: id,
    action: action,
    account: account,
    secret: secret,
    version: version,
    periodDays: periodDays,
    nextDate: nextDate,
    renewedOn: renewedOn,
    reason: reason,
  );

  Map<String, Object> toJson() => <String, Object>{
    'edit_id': editId,
    'action': action.name,
    'account': account,
    'secret': secret,
    'version': ?version,
    'period_days': ?periodDays,
    'next_date': ?(nextDate == null ? null : dayText(nextDate!)),
    'renewed_on': ?(renewedOn == null ? null : dayText(renewedOn!)),
    'reason': ?reason,
  };
}

/// What the page knows about one edit.
sealed class EditOutcome {
  const EditOutcome();
}

final class EditSaved extends EditOutcome {
  const EditSaved();
}

final class EditNotSaved extends EditOutcome {
  const EditNotSaved(this.code, {this.checkAccess = false});

  /// A code of the API, or null when nothing was sent.
  final String? code;

  /// The server refused the access, which has to be read again.
  final bool checkAccess;
}

/// It may be saved.
final class EditNotConfirmed extends EditOutcome {
  const EditNotConfirmed({this.spent = false});

  /// The server will not take the same identifier as a new request.
  final bool spent;
}
