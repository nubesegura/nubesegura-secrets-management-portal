import 'renewal_models.dart';

/// What the server lets the user do.
enum Access {
  secops,
  auditor,
  none;

  /// Some screen of the portal is for this user.
  bool get entersPortal => this != none;

  /// Sees the secrets and, with two destinations, the menu.
  bool get changesSecrets => this == secops;
}

enum Environment { development, production, practice }

/// Why a secret cannot be changed here.
enum WhyNot { rotates, managed, replica }

Never _invalid() => throw const FormatException('invalid answer');

T _named<T extends Enum>(List<T> values, Object? name) {
  for (final T value in values) {
    if (value.name == name) return value;
  }
  _invalid();
}

WhyNot? _whyNot(Object? name) =>
    name == null ? null : _named(WhyNot.values, name);

class Account {
  const Account(this.slug, this.name, this.environment, {this.id});

  factory Account.fromJson(Object? json) {
    if (json
        case {
              'slug': final String slug,
              'name': final String name,
              'environment': final Object? environment,
            } &&
            final Map<String, Object?> fields) {
      // A server of another version may not send it.
      final Object? id = fields['account_id'];
      if (id is String?) {
        return Account(
          slug,
          name,
          _named(Environment.values, environment),
          id: id,
        );
      }
    }
    _invalid();
  }

  final String slug;
  final String name;
  final Environment environment;

  /// The ID of the account in AWS.
  final String? id;
}

/// The answer of `GET /api/session`.
class SessionInfo {
  const SessionInfo(this.access, this.accounts, {required this.practice});

  factory SessionInfo.fromJson(Object? json) => switch (json) {
    {
      'access': final Object? access,
      'mode': final String mode,
      'accounts': final List<Object?> accounts,
    } =>
      SessionInfo(_named(Access.values, access), <Account>[
        for (final Object? a in accounts) Account.fromJson(a),
      ], practice: mode == 'practice'),
    _ => _invalid(),
  };

  final Access access;
  final List<Account> accounts;

  /// No real account is connected.
  final bool practice;
}

class SecretItem {
  const SecretItem({
    required this.secret,
    required this.name,
    required this.description,
    required this.lastChanged,
    required this.whyNot,
  });

  factory SecretItem.fromJson(Object? json) => switch (json) {
    {
      'secret': final String secret,
      'name': final String name,
      'description': final String? description,
      'last_changed': final String? lastChanged,
      'changeable': final bool changeable,
      'why_not': final Object? whyNot,
    }
        when changeable == (whyNot == null) =>
      SecretItem(
        secret: secret,
        name: name,
        description: description,
        lastChanged: lastChanged == null ? null : DateTime.parse(lastChanged),
        whyNot: _whyNot(whyNot),
      ),
    _ => _invalid(),
  };

  /// The name with the suffix of AWS.
  final String secret;
  final String name;
  final String? description;
  final DateTime? lastChanged;
  final WhyNot? whyNot;
}

class SecretList {
  const SecretList(this.secrets, {required this.complete});

  factory SecretList.fromJson(Object? json) => switch (json) {
    {'complete': final bool complete, 'secrets': final List<Object?> secrets} =>
      SecretList(<SecretItem>[
        for (final Object? s in secrets) SecretItem.fromJson(s),
      ], complete: complete),
    _ => _invalid(),
  };

  final List<SecretItem> secrets;

  /// False when not all the secrets of the account are listed.
  final bool complete;
}

/// What the change form needs. Never the value.
class SecretForm {
  const SecretForm({
    required this.secret,
    required this.whyNot,
    required this.expectedVersion,
    required this.keyId,
    required this.publicKey,
  });

  factory SecretForm.fromJson(Object? json) => switch (json) {
    {
      'secret': final String secret,
      'why_not': final Object? whyNot,
      'expected_version': final String? expectedVersion,
      'key_id': final String keyId,
      'public_key': final String publicKey,
    } =>
      SecretForm(
        secret: secret,
        whyNot: _whyNot(whyNot),
        expectedVersion: expectedVersion,
        keyId: keyId,
        publicKey: publicKey,
      ),
    _ => _invalid(),
  };

  final String secret;
  final WhyNot? whyNot;

  /// Null for a secret without a value.
  final String? expectedVersion;
  final String keyId;
  final String publicKey;
}

enum ChangeStatus { changed, notChanged, unknown }

/// What a change did to the next date of a registered secret.
enum RenewalStatus { updated, kept, notUpdated, notChecked }

/// The register as a change left it.
class ChangeRenewal {
  const ChangeRenewal(this.status, [this.nextDate]);

  /// Null when the secret is not registered, or for a server of another
  /// version. It never fails: the secret did change, whatever it says of the
  /// date, so what cannot be read is a date to check.
  static ChangeRenewal? fromJson(Object? json) {
    if (json == null) return null;
    const ChangeRenewal unread = ChangeRenewal(RenewalStatus.notChecked);
    if (json case {'status': final String status}) {
      if (status == 'not_updated') {
        return const ChangeRenewal(RenewalStatus.notUpdated);
      }
      final RenewalStatus? moved = switch (status) {
        'updated' => RenewalStatus.updated,
        'kept' => RenewalStatus.kept,
        _ => null,
      };
      if (json case {'next_date': final String text} when moved != null) {
        final DateTime? date = DateTime.tryParse('${text}T00:00:00Z');
        if (date != null) return ChangeRenewal(moved, date);
      }
    }
    return unread;
  }

  final RenewalStatus status;

  /// Only of `updated` and `kept`.
  final DateTime? nextDate;
}

/// What the page knows about one attempt.
class ChangeOutcome {
  const ChangeOutcome.changed(
    this.time, {
    required this.noticeFailed,
    this.renewal,
  }) : status = ChangeStatus.changed,
       cause = null,
       checkAccess = false;

  const ChangeOutcome.notChanged(
    this.cause, {
    this.time,
    this.noticeFailed = false,
    this.checkAccess = false,
  }) : status = ChangeStatus.notChanged,
       renewal = null;

  const ChangeOutcome.unknown({
    this.time,
    this.noticeFailed = false,
    this.checkAccess = false,
  }) : status = ChangeStatus.unknown,
       cause = null,
       renewal = null;

  final ChangeStatus status;

  /// A code of the API, or `not_recorded` or `too_many_requests`.
  final String? cause;
  final DateTime? time;
  final bool noticeFailed;

  /// The server refused the access, which has to be read again.
  final bool checkAccess;

  /// Only of a change that was made.
  final ChangeRenewal? renewal;
}

/// A change of a secret, or an edit of the register of renewals.
enum RecordKind { change, renewal }

enum RecordResult { changed, failed, rejected, unknown }

enum Notice { sent, failed, notConfirmed }

/// One attempt or edit, as the history tells it. What could not be read is null.
class HistoryRecord {
  const HistoryRecord({
    required this.changeId,
    required this.time,
    required this.userName,
    required this.account,
    required this.environment,
    required this.secret,
    required this.way,
    required this.keyName,
    required this.reason,
    required this.result,
    required this.cause,
    required this.notice,
    required this.practice,
    this.kind = RecordKind.change,
    this.action,
    this.periodBefore,
    this.periodAfter,
    this.dateBefore,
    this.dateAfter,
    this.nextDate,
  });

  factory HistoryRecord.fromJson(Object? json) {
    if (json
        case {
              'change_id': final String changeId,
              'time': final String time,
              'user_name': final String userName,
              'account': final String? account,
              'environment': final String? environment,
              'secret': final String? secret,
              'way': final String? way,
              'key_name': final String? keyName,
              'reason': final String? reason,
              'cause': final String? cause,
              'notice': final String notice,
              'practice': final bool practice,
            } &&
            final Map<String, Object?> fields) {
      return HistoryRecord(
        changeId: changeId,
        time: DateTime.parse(time),
        userName: userName,
        account: account,
        environment: environment == null
            ? null
            : _named(Environment.values, environment),
        secret: secret,
        way: way,
        keyName: keyName,
        reason: reason,
        // A result that is missing is never taken as a change.
        result:
            RecordResult.values.asNameMap()[fields['result']] ??
            RecordResult.unknown,
        cause: cause,
        notice: switch (notice) {
          'sent' => Notice.sent,
          'failed' => Notice.failed,
          _ => Notice.notConfirmed,
        },
        practice: practice,
        // A server of another version sends no kind: all are changes.
        kind: fields['kind'] == 'renewal'
            ? RecordKind.renewal
            : RecordKind.change,
        action: _optional<String>(fields['action']),
        periodBefore: _optional<int>(fields['period_before']),
        periodAfter: _optional<int>(fields['period_after']),
        dateBefore: _day(fields['date_before']),
        dateAfter: _day(fields['date_after']),
        nextDate: _day(fields['next_date']),
      );
    }
    _invalid();
  }

  final String changeId;
  final DateTime time;
  final String userName;

  /// The slug of the account.
  final String? account;
  final Environment? environment;
  final String? secret;
  final String? way;
  final String? keyName;

  /// Written by a person: plain text only.
  final String? reason;
  final RecordResult result;
  final String? cause;
  final Notice notice;
  final bool practice;
  final RecordKind kind;

  /// The next renewal that a change set; null when it moved no date.
  final DateTime? nextDate;

  /// What follows is only of an edit, and null where it does not exist.

  /// Also one that this version of the page does not know.
  final String? action;
  final int? periodBefore;
  final int? periodAfter;
  final DateTime? dateBefore;
  final DateTime? dateAfter;
}

T? _optional<T>(Object? value) => value is T? ? value : _invalid();

DateTime? _day(Object? value) {
  final String? text = _optional<String>(value);
  return text == null ? null : parseDay(text);
}

/// A page of `GET /api/history`.
class HistoryPage {
  const HistoryPage(this.records, this.searchedUntil, this.next);

  factory HistoryPage.fromJson(Object? json) => switch (json) {
    {
      'records': final List<Object?> records,
      'searched_until': final String searchedUntil,
      'next': final String? next,
    } =>
      HistoryPage(
        <HistoryRecord>[
          for (final Object? r in records) HistoryRecord.fromJson(r),
        ],
        DateTime.parse(searchedUntil),
        next,
      ),
    _ => _invalid(),
  };

  final List<HistoryRecord> records;

  /// How far back this page looked.
  final DateTime searchedUntil;

  /// Null is the only sign of the end.
  final String? next;
}
