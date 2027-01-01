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

/// The value cases of `tests/cases/changes.json`, for the VM and the browser.
void valueCases(Map<String, Object?> Function() cases) {
  const Map<ValueProblem, String> codes = <ValueProblem, String>{
    EmptyValue(): 'empty_value',
    TooLarge(): 'too_large',
    NotAnObject(): 'not_json_object',
  };

  for (final (String list, ChangeWay way) in <(String, ChangeWay)>[
    ('whole_json', ChangeWay.json),
    ('plain_text', ChangeWay.text),
  ]) {
    test('the values of the shared cases: $list', () {
      for (final Object? c in cases()[list]! as List<Object?>) {
        final Map<String, Object?> it = c! as Map<String, Object?>;
        final ValueProblem? problem = valueProblem(way, _text(it['value']));

        expect(
          problem is InvalidJson ? 'invalid_json' : codes[problem],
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

  test('the place of a JSON error is where the text stops being valid', () {
    for (final (String text, int line, int column) in <(String, int, int)>[
      ('{\n  "a": "x"\n  "b": "y",\n  "c": "z",\n  "d": "w"\n}', 3, 3),
      ('{"a": 1,\n "a": 2}', 2, 2),
      ('{"\u{1F511}": tru}', 1, 7),
      ('{"a":[1,]}', 1, 9),
    ]) {
      expect(
        valueProblem(ChangeWay.json, text),
        isA<InvalidJson>()
            .having((InvalidJson e) => e.line, 'line', line)
            .having((InvalidJson e) => e.column, 'column', column),
        reason: text,
      );
    }
  });
}
