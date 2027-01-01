import 'package:flutter/foundation.dart';

import 'api_client.dart';
import 'load_controller.dart';
import 'models.dart';

/// The chosen account, its list and the search, kept while a secret is open.
class SecretsBrowser extends ChangeNotifier {
  SecretsBrowser(this.api);

  final ApiClient api;
  Account? account;
  LoadController<SecretList>? list;
  String search = '';

  void choose(Account chosen) {
    account = chosen;
    search = '';
    reload();
  }

  /// Asks for the list of the chosen account again.
  void reload() {
    final Account? chosen = account;
    if (chosen == null) return;
    list?.dispose();
    list = LoadController<SecretList>(() => api.secrets(chosen.slug))..load();
    notifyListeners();
  }

  /// Forgets what the server said.
  void clear() {
    list?.dispose();
    list = null;
    account = null;
    search = '';
    notifyListeners();
  }

  void find(String text) {
    search = text;
    notifyListeners();
  }

  @override
  void dispose() {
    list?.dispose();
    super.dispose();
  }
}
