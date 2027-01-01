import 'package:flutter/foundation.dart';

import 'models.dart';

/// Asks the browser to confirm before the page is closed or loaded again.
typedef UnloadGuard = void Function({required bool ask});

/// The secret being changed: its name stays out of the address.
class OpenSecret extends ChangeNotifier {
  OpenSecret(this._guard);

  final UnloadGuard _guard;
  Account? account;
  SecretItem? item;

  /// Something is written and was not sent.
  bool dirty = false;

  /// The review is open: the screen cannot be left.
  bool locked = false;

  /// What came of the attempt, once sent. Kept while the access is read again.
  ChangeOutcome? outcome;

  /// The result is shown.
  bool get done => outcome != null;

  void open(Account of, SecretItem secret) {
    account = of;
    item = secret;
    locked = false;
    outcome = null;
    written(false);
    notifyListeners();
  }

  void written(bool something) {
    if (dirty == something) return;
    dirty = something;
    _guard(ask: something);
  }

  void finished(ChangeOutcome result) {
    outcome = result;
    written(false);
    notifyListeners();
  }

  /// Forgets the secret, so its screen is not built again.
  void close() {
    item = null;
    outcome = null;
    locked = false;
    written(false);
  }
}
