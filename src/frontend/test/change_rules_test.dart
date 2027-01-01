import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/api/change_rules.dart';

import 'support/value_cases.dart';

void main() {
  valueCases(
    () =>
        jsonDecode(File('../../tests/cases/changes.json').readAsStringSync())
            as Map<String, Object?>,
  );

  test('a reason has 10 to 500 code points', () {
    expect(isReasonValid('a' * 9), isFalse);
    expect(isReasonValid('a' * 10), isTrue);
    expect(isReasonValid('\u{1F511}' * 500), isTrue);
    expect(isReasonValid('\u{1F511}' * 501), isFalse);
  });
}
