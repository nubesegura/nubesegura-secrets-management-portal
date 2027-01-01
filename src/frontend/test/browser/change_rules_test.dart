@TestOn('browser')
library;

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import '../support/value_cases.dart';

/// `tests/cases/changes.json`, handed over by `scripts/ci_local.sh`.
const String _cases = String.fromEnvironment('CHANGE_CASES');

void main() {
  // The decoder of the browser is not the one of the VM.
  valueCases(
    () => jsonDecode(utf8.decode(base64Decode(_cases))) as Map<String, Object?>,
  );
}
