import 'dart:js_interop';

import 'package:web/web.dart' as web;

/// What would take the text of the focused field out of the page. Pasting is
/// not among them.
const List<String> _leaks = <String>['copy', 'cut', 'contextmenu', 'dragstart'];

final JSFunction _refuse = ((web.Event event) => event.preventDefault()).toJS;

/// While asked, the browser copies nothing and shows no menu of its own.
void blockClipboard({required bool block}) {
  for (final String type in _leaks) {
    block
        ? web.window.addEventListener(type, _refuse, true.toJS)
        : web.window.removeEventListener(type, _refuse, true.toJS);
  }
}
