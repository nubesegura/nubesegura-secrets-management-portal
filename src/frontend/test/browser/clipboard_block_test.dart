@TestOn('browser')
library;

import 'dart:js_interop';
import 'dart:js_interop_unsafe';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/app/clipboard_block.dart';
import 'package:web/web.dart' as web;

/// Sends an event of [type] from a text area, as the browser would, and tells
/// whether the browser may go on with it.
bool _allowed(String type) {
  final web.HTMLTextAreaElement field = web.HTMLTextAreaElement();
  web.document.body!.appendChild(field);
  final web.Event event = (globalContext['Event']! as JSFunction)
      .callAsConstructor<web.Event>(
        type.toJS,
        <String, Object>{'bubbles': true, 'cancelable': true}.jsify(),
      );
  final bool allowed = field.dispatchEvent(event);
  field.remove();
  return allowed;
}

void main() {
  test('while asked, nothing is copied out and pasting still works', () {
    addTearDown(() => blockClipboard(block: false));

    blockClipboard(block: true);
    for (final String type in <String>[
      'copy',
      'cut',
      'contextmenu',
      'dragstart',
    ]) {
      expect(_allowed(type), isFalse, reason: type);
    }
    expect(_allowed('paste'), isTrue);

    blockClipboard(block: false);
    expect(_allowed('copy'), isTrue);
  });
}
