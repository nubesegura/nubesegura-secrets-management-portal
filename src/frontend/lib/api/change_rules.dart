import 'dart:convert';

import '../crypto/envelope.dart';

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
    return InvalidJson(before.length, before.last.length + 1);
  }

  final int line;
  final int column;
}

ValueProblem? valueProblem(ChangeWay way, String value) {
  if (value.isEmpty) return const EmptyValue();
  if (!isWellFormed(value)) return const BrokenText();
  if (utf8.encode(value).length > maxValueBytes) return const TooLarge();
  if (way != ChangeWay.json) return null;
  final Object? decoded;
  try {
    decoded = jsonDecode(value);
  } on FormatException catch (error) {
    return InvalidJson.at(value, error.offset ?? value.length);
  }
  if (decoded is! Map) return const NotAnObject();
  final int? repeated = _repeatedName(value);
  return repeated == null ? null : InvalidJson.at(value, repeated);
}

/// A reason has 10 to 500 code points.
bool isReasonValid(String reason) {
  final int length = reason.runes.length;
  return length >= 10 && length <= 500;
}

final RegExp _token = RegExp(r'"(?:[^"\\]|\\.)*"(\s*:)?|[{}]');

/// The offset of the first name that an object of the valid JSON [text]
/// repeats, which the decoder accepts without a word.
int? _repeatedName(String text) {
  final List<Set<Object?>> objects = <Set<Object?>>[];
  for (final RegExpMatch match in _token.allMatches(text)) {
    final String token = match[0]!;
    if (token == '{') {
      objects.add(<Object?>{});
    } else if (token == '}') {
      objects.removeLast();
    } else if (match[1] case final String colon) {
      final Object? name = jsonDecode(
        token.substring(0, token.length - colon.length),
      );
      if (!objects.last.add(name)) return match.start;
    }
  }
  return null;
}
