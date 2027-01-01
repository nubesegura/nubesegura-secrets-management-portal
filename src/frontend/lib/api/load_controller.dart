import 'package:flutter/foundation.dart';

import '../session/session.dart';
import 'api_client.dart';

sealed class LoadState<T> {
  const LoadState();
}

final class Loading<T> extends LoadState<T> {
  const Loading();
}

final class Loaded<T> extends LoadState<T> {
  const Loaded(this.data);

  final T data;
}

final class Failed<T> extends LoadState<T> {
  const Failed(this.failure);

  final ApiFailure failure;
}

/// One request and its outcome, for a screen.
class LoadController<T> extends ChangeNotifier {
  LoadController(this._fetch);

  final Future<T> Function() _fetch;
  LoadState<T> _state = Loading<T>();
  bool _disposed = false;

  LoadState<T> get state => _state;

  Future<void> load() async {
    _set(Loading<T>());
    try {
      _set(Loaded<T>(await _fetch()));
    } on ApiFailure catch (failure) {
      _set(Failed<T>(failure));
    } on SessionEnded {
      // The page is leaving or shows the login screens: stay loading.
    }
  }

  void _set(LoadState<T> state) {
    if (_disposed) return;
    _state = state;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
