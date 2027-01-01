import 'dart:convert';
import 'dart:math';

/// The browser cannot encrypt, so there is nothing to send.
class CannotEncrypt implements Exception {
  const CannotEncrypt();
}

enum ChangeWay { text, json, key }

/// A UUID of version 4 that identifies one attempt.
String newChangeId([Random? random]) {
  final Random source = random ?? Random.secure();
  final List<int> bytes = List<int>.generate(16, (_) => source.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final String hex = <String>[
    for (final int byte in bytes) byte.toRadixString(16).padLeft(2, '0'),
  ].join();
  return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-'
      '${hex.substring(12, 16)}-${hex.substring(16, 20)}-${hex.substring(20)}';
}

/// What is changed, and why. Its text is authenticated with the value.
class ChangeContext {
  const ChangeContext({
    required this.changeId,
    required this.user,
    required this.account,
    required this.secret,
    required this.way,
    required this.keyName,
    required this.expectedVersion,
    required this.reason,
    required this.keyId,
  });

  final String changeId;

  /// The `sub` of the token.
  final String user;
  final String account;
  final String secret;
  final ChangeWay way;

  /// Only for [ChangeWay.key].
  final String? keyName;

  /// Null for a secret without a value.
  final String? expectedVersion;
  final String reason;
  final String keyId;

  /// The exact text that travels, with every field in this order.
  String toText() => jsonEncode(<String, Object?>{
    'v': 1,
    'change_id': changeId,
    'user': user,
    'account': account,
    'secret': secret,
    'way': way.name,
    'key_name': keyName,
    'expected_version': expectedVersion,
    'reason': reason,
    'key_id': keyId,
  });
}

/// The body of `POST /api/changes`, in base64 except the context.
class Envelope {
  const Envelope({
    required this.context,
    required this.wrappedKey,
    required this.iv,
    required this.ciphertext,
  });

  final String context;
  final String wrappedKey;
  final String iv;
  final String ciphertext;

  Map<String, String> toJson() => <String, String>{
    'context': context,
    'wrapped_key': wrappedKey,
    'iv': iv,
    'ciphertext': ciphertext,
  };
}
