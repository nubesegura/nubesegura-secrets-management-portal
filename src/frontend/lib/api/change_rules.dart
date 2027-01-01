import 'dart:convert';

import '../crypto/envelope.dart';
import 'json_check.dart';

const int maxValueBytes = 65536;

/// What is wrong with a new value before it leaves the page. The server checks
/// all of it again.
sealed class ValueProblem {
  const ValueProblem();
}

final class EmptyValue extends ValueProblem {
  const EmptyValue();
}

/// Half of a character, which would be replaced on the way.
final class BrokenText extends ValueProblem {
  const BrokenText();
}

/// False with a surrogate that has no pair.
bool isWellFormed(String text) =>
    text.runes.every((int rune) => rune < 0xD800 || rune > 0xDFFF);

final class TooLarge extends ValueProblem {
  const TooLarge();
}

final class NotAnObject extends ValueProblem {
  const NotAnObject();
}

/// Where the JSON stops being valid; both numbers start at 1.
final class InvalidJson extends ValueProblem {
  const InvalidJson(this.line, this.column);

  factory InvalidJson.at(String text, int offset) {
    final List<String> before = text.substring(0, offset).split('\n');
    // Columns count characters, not code units.
    return InvalidJson(before.length, before.last.runes.length + 1);
  }

  final int line;
  final int column;
}

ValueProblem? valueProblem(ChangeWay way, String value) {
  if (value.isEmpty) return const EmptyValue();
  if (!isWellFormed(value)) return const BrokenText();
  if (utf8.encode(value).length > maxValueBytes) return const TooLarge();
  if (way != ChangeWay.json) return null;
  final int? wrong = jsonErrorAt(value);
  if (wrong != null) return InvalidJson.at(value, wrong);
  return value.trimLeft().startsWith('{') ? null : const NotAnObject();
}

/// A reason has 10 to 500 code points.
bool isReasonValid(String reason) {
  final int length = reason.runes.length;
  return length >= 10 && length <= 500;
}
