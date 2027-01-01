import 'dart:js_interop';

import 'package:web/web.dart' as web;

final JSFunction _beforeUnload = ((web.BeforeUnloadEvent event) {
  event.preventDefault();
  // For the browsers that ignore the call above.
  event.returnValue = 'unsaved';
}).toJS;

/// The same listener is added once, however often it is asked.
void askBeforeUnload({required bool ask}) => ask
    ? web.window.addEventListener('beforeunload', _beforeUnload)
    : web.window.removeEventListener('beforeunload', _beforeUnload);
