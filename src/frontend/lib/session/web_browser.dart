import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'browser.dart';

class WebBrowser implements Browser {
  /// A page restored by "Back" keeps what it showed before, so it is loaded
  /// again.
  WebBrowser() {
    web.window.addEventListener(
      'pageshow',
      ((web.Event event) {
        if ((event as web.PageTransitionEvent).persisted) reload();
      }).toJS,
    );
  }

  static const String _key = 'secrets-portal.login';
  final web.BroadcastChannel _channel = web.BroadcastChannel(
    'secrets-portal.session',
  );

  @override
  void announceSignOut() => _channel.postMessage('sign-out'.toJS);

  @override
  void onSignOutElsewhere(void Function() listener) {
    _channel.onmessage = ((web.MessageEvent _) => listener()).toJS;
  }

  @override
  Uri get location => Uri.parse(web.window.location.href);

  @override
  void replaceAddress(Uri address) {
    web.window.history.replaceState(null, '', address.toString());
  }

  @override
  void leaveTo(Uri address) => web.window.location.replace(address.toString());

  void reload() => web.window.location.reload();

  @override
  String? readPending() => web.window.sessionStorage.getItem(_key);

  @override
  void writePending(String value) {
    web.window.sessionStorage.setItem(_key, value);
  }

  @override
  void clearPending() => web.window.sessionStorage.removeItem(_key);
}
