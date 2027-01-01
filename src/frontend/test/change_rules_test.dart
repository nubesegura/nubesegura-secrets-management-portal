import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/api/change_rules.dart';
import 'package:secrets_portal/crypto/envelope.dart';

/// A text of the shared cases, which may be written as a repetition.
String _text(Object? value) => switch (value) {
  {
    'prefix': final String prefix,
    'repeat': final String repeat,
    'count': final int count,
    'suffix': final String suffix,
  } =>
    '$prefix${repeat * count}$suffix',
  _ => value! as String,
};

void main() {
  final Map<String, Object?> cases = jsonDecode(
    File('../../tests/cases/changes.json').readAsStringSync(),
  ) as Map<String, Object?>;
  const Map<Type, String> codes = <Type, String>{
    EmptyValue: 'empty_value',
    TooLarge: 'too_large',
    NotAnObject: 'not_json_object',
    InvalidJson: 'invalid_json',
  };

  for (final (String list, ChangeWay way) in <(String, ChangeWay)>[
    ('whole_json', ChangeWay.json),
    ('plain_text', ChangeWay.text),
  ]) {
    test('the values of the shared cases: $list', () {
      for (final Object? c in cases[list]! as List<Object?>) {
        final Map<String, Object?> it = c! as Map<String, Object?>;
        final ValueProblem? problem = valueProblem(way, _text(it['value']));

        expect(
          codes[problem.runtimeType],
          it['code'],
          reason: it['name']! as String,
        );
        if (problem case InvalidJson(:final int line, :final int column)
            when it['line'] != null) {
          expect((line, column), (it['line'], it['column']));
        }
      }
    });
  }

  test('a reason has 10 to 500 code points', () {
    expect(isReasonValid('a' * 9), isFalse);
    expect(isReasonValid('a' * 10), isTrue);
    expect(isReasonValid('\u{1F511}' * 500), isTrue);
    expect(isReasonValid('\u{1F511}' * 501), isFalse);
  });
}
