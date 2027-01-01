import 'dart:async';

/// The browser tests draw nothing, so they skip the fonts of the other tests.
Future<void> testExecutable(FutureOr<void> Function() testMain) async =>
    testMain();
