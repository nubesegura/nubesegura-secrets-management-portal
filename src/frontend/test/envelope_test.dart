import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/crypto/envelope.dart';

Map<String, Object?> _read(String name) =>
    jsonDecode(File('../../tests/cases/$name').readAsStringSync())
        as Map<String, Object?>;

/// Builds the context again from the fields of [text].
String _rebuilt(String text) {
  final Map<String, Object?> f = jsonDecode(text) as Map<String, Object?>;
  return ChangeContext(
    changeId: f['change_id']! as String,
    user: f['user']! as String,
    account: f['account']! as String,
    secret: f['secret']! as String,
    way: ChangeWay.values.byName(f['way']! as String),
    keyName: f['key_name'] as String?,
    expectedVersion: f['expected_version'] as String?,
    reason: f['reason']! as String,
    keyId: f['key_id']! as String,
  ).toText();
}

void main() {
  test('the context is the text of the shared cases, byte by byte', () {
    final List<String> accepted = <String>[
      _read('envelope.json')['context']! as String,
      for (final Object? c in _read('changes.json')['contexts']! as List)
        if (c case {'context': final String context, 'code': null}) context,
    ];

    expect(accepted.length, greaterThan(1));
    for (final String context in accepted) {
      expect(utf8.encode(_rebuilt(context)), utf8.encode(context));
    }
  });

  test('every attempt has its own UUID of version 4', () {
    final RegExp uuid4 = RegExp(
      r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    );
    final Set<String> ids = <String>{newChangeId(), newChangeId()};

    expect(ids, hasLength(2));
    expect(ids, everyElement(matches(uuid4)));
  });
}
