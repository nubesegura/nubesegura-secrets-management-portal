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
  const Account(this.slug, this.name, this.environment);

  factory Account.fromJson(Object? json) => switch (json) {
    {
      'slug': final String slug,
      'name': final String name,
      'environment': final Object? environment,
    } =>
      Account(slug, name, _named(Environment.values, environment)),
    _ => _invalid(),
  };

  final String slug;
  final String name;
  final Environment environment;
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

/// What the page knows about one attempt.
class ChangeOutcome {
  const ChangeOutcome.changed(this.time, {required this.noticeFailed})
    : status = ChangeStatus.changed,
      cause = null,
      checkAccess = false;

  const ChangeOutcome.notChanged(
    this.cause, {
    this.time,
    this.noticeFailed = false,
    this.checkAccess = false,
  }) : status = ChangeStatus.notChanged;

  const ChangeOutcome.unknown({
    this.time,
    this.noticeFailed = false,
    this.checkAccess = false,
  }) : status = ChangeStatus.unknown,
       cause = null;

  final ChangeStatus status;

  /// A code of the API, or `not_recorded` or `too_many_requests`.
  final String? cause;
  final DateTime? time;
  final bool noticeFailed;

  /// The server refused the access, which has to be read again.
  final bool checkAccess;
}
