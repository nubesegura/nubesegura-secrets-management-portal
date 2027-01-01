@TestOn('browser')
library;

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/session/web_browser.dart';

void main() {
  test('what the session keeps, and what another tab hears', () async {
    final WebBrowser browser = WebBrowser();
    final Uri start = browser.location;

    browser.writePending('FAKE-pending');
    expect(browser.readPending(), 'FAKE-pending');
    browser.clearPending();
    expect(browser.readPending(), isNull);

    browser.replaceAddress(start.replace(fragment: '/history'));
    expect(browser.location.fragment, '/history');
    browser.replaceAddress(start);

    final Completer<void> heard = Completer<void>();
    WebBrowser().onSignOutElsewhere(heard.complete);
    browser.announceSignOut();
    await heard.future.timeout(const Duration(seconds: 5));
  });
}
