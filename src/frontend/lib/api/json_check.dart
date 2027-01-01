import 'dart:convert';

final RegExp _space = RegExp(r'[ \t\n\r]*');
final RegExp _string = RegExp(
  r'"[^"\\\x00-\x1f]*(?:\\(?:["\\/bfnrt]|u[0-9a-fA-F]{4})[^"\\\x00-\x1f]*)*"',
);
final RegExp _scalar = RegExp(
  r'-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?|true|false|null',
);

/// The offset of the first thing that keeps [text] from being JSON without
/// repeated names, or null. The decoder of the browser tells no offset, and no
/// decoder tells of a repeated name.
int? jsonErrorAt(String text) {
  // The names of each open object; null for an open list.
  final List<Set<Object?>?> open = <Set<Object?>?>[];
  int at = 0;

  int after(int from) => _space.matchAsPrefix(text, from)!.end;
  bool sees(String character) => at < text.length && text[at] == character;

  /// Reads a name and its colon; gives the offset of what is wrong.
  int? name() {
    final Match? match = _string.matchAsPrefix(text, at);
    if (match == null || !open.last!.add(jsonDecode(match[0]!))) return at;
    at = after(match.end);
    if (!sees(':')) return at;
    at = after(at + 1);
    return null;
  }

  at = after(0);
  while (true) {
    // A value starts here.
    if (sees('{')) {
      at = after(at + 1);
      if (!sees('}')) {
        open.add(<Object?>{});
        final int? wrong = name();
        if (wrong != null) return wrong;
        continue;
      }
      at++;
    } else if (sees('[')) {
      at = after(at + 1);
      if (!sees(']')) {
        open.add(null);
        continue;
      }
      at++;
    } else {
      final Match? match =
          _string.matchAsPrefix(text, at) ?? _scalar.matchAsPrefix(text, at);
      if (match == null) return at;
      at = match.end;
    }
    // After a value: close what ends here, up to a comma.
    while (true) {
      at = after(at);
      if (open.isEmpty) return at == text.length ? null : at;
      final bool object = open.last != null;
      if (sees(',')) {
        at = after(at + 1);
        if (object) {
          final int? wrong = name();
          if (wrong != null) return wrong;
        }
        break;
      }
      if (!sees(object ? '}' : ']')) return at;
      open.removeLast();
      at++;
    }
  }
}
