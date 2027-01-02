import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../session/session.dart';
import 'api_client.dart';
import 'models.dart';
import 'open_secret.dart';
import 'renewal_models.dart';

/// Why an entry is not as when it was registered.
enum SecretMark { gone, rotates, managed, replica, notConnected, unchecked }

/// What the screen says on top of an entry or of the list after an edit.
enum RenewalNotice { changedMeanwhile, notConfirmed }

/// The register, the marks of its secrets, the filter, the open entry and what
/// its forms hold. Lives in memory only.
class RenewalsBrowser extends ChangeNotifier {
  RenewalsBrowser(this.api, this._guard);

  final ApiClient api;
  final UnloadGuard _guard;

  RenewalList? data;
  ApiFailure? failure;
  DueFilter filter = DueFilter.all;
  RenewalNotice? notice;

  /// The entry whose row takes the focus when the list is seen again.
  String? focusRow;

  /// Without a connected account there is nothing to register.
  bool get canRegister => _accounts.isNotEmpty;

  /// A form has something that was not saved.
  bool get dirty => _dirty;
  bool _dirty = false;

  /// An edit is on its way: its form cannot be left.
  bool locked = false;

  RenewalEntry? get selected => _entry(_selected);
  String? _selected;

  /// The identifiers of edits without a confirmation, by what they ask. The
  /// same edit tried again is the same request for the server.
  final Map<String, ({String secret, String editId})> _unconfirmed =
      <String, ({String secret, String editId})>{};

  final Map<String, SecretMark> _marks = <String, SecretMark>{};

  /// The registered secrets as their accounts list them.
  final Map<String, SecretItem> _items = <String, SecretItem>{};
  List<Account> _accounts = const <Account>[];
  bool _checks = false;
  bool _started = false;
  int _newest = 0;

  SecretMark? markOf(RenewalEntry entry) => _marks[entry.key];

  /// A mark that is certain leaves only "Remove".
  bool onlyRemove(RenewalEntry entry) =>
      markOf(entry) != null && markOf(entry) != SecretMark.unchecked;

  /// What the form of a new value takes. Until the account was read only the
  /// names are known, and the form itself asks whether it can be changed.
  SecretItem secretOf(RenewalEntry entry) =>
      _items[entry.key] ??
      SecretItem(
        secret: entry.secret,
        name: entry.name,
        description: null,
        lastChanged: null,
        whyNot: null,
      );

  RenewalEntry? _entry(String? key) =>
      data?.entries.where((RenewalEntry e) => e.key == key).firstOrNull;

  /// Loads the register, unless it is there. The marks need [check].
  void start(List<Account> accounts, {required bool check}) {
    if (_started) return;
    _accounts = accounts;
    _checks = check;
    unawaited(reload());
  }

  /// Reads the register again, keeping what is shown until it arrives, and
  /// then asks for the marks.
  Future<void> reload() async {
    final int request = ++_newest;
    _started = true;
    failure = null;
    notifyListeners();
    try {
      final RenewalList list = await api.renewals();
      if (request != _newest) return;
      data = list;
      notifyListeners();
      unawaited(_check(request, list));
    } on ApiFailure catch (error) {
      if (request != _newest) return;
      data = null;
      failure = error;
      notifyListeners();
    } on SessionEnded {
      // The page is leaving or shows the login screens.
    }
  }

  /// An account that is not connected is known without entering any. The
  /// others are entered only with [_checks], one after another, so that the
  /// dates never wait.
  Future<void> _check(int request, RenewalList list) async {
    final Set<String> connected = <String>{
      for (final Account a in _accounts) a.slug,
    };
    final Map<String, List<RenewalEntry>> byAccount =
        <String, List<RenewalEntry>>{};
    for (final RenewalEntry e in list.entries) {
      if (connected.contains(e.account)) {
        (byAccount[e.account] ??= <RenewalEntry>[]).add(e);
      } else {
        _marks[e.key] = SecretMark.notConnected;
      }
    }
    notifyListeners();
    if (!_checks) return;
    for (final Account account in _accounts) {
      final List<RenewalEntry>? entries = byAccount[account.slug];
      if (entries == null) continue;
      SecretList? secrets;
      try {
        secrets = await api.secrets(account.slug, check: true);
      } on ApiFailure {
        // Not checked, which is never the same as gone.
      } on SessionEnded {
        return;
      }
      if (request != _newest) return;
      for (final RenewalEntry e in entries) {
        final SecretItem? item = secrets?.secrets
            .where((SecretItem s) => s.secret == e.secret)
            .firstOrNull;
        if (item != null) _items[e.key] = item;
        final SecretMark? mark = _markIn(secrets, item);
        if (mark == null) {
          _marks.remove(e.key);
        } else {
          _marks[e.key] = mark;
        }
      }
      notifyListeners();
    }
  }

  SecretMark? _markIn(SecretList? list, SecretItem? item) {
    if (list == null) return SecretMark.unchecked;
    if (item == null) {
      return list.complete ? SecretMark.gone : SecretMark.unchecked;
    }
    return switch (item.whyNot) {
      null => null,
      WhyNot.rotates => SecretMark.rotates,
      WhyNot.managed => SecretMark.managed,
      WhyNot.replica => SecretMark.replica,
    };
  }

  void choose(DueFilter chosen) {
    filter = chosen;
    notifyListeners();
  }

  void open(RenewalEntry entry) {
    _selected = entry.key;
    focusRow = entry.key;
    notice = null;
    notifyListeners();
  }

  /// Nothing to tell: a form of another action is about to be shown.
  void quiet() {
    notice = null;
  }

  void written(bool something) {
    if (_dirty == something) return;
    _dirty = something;
    _guard(ask: something);
  }

  /// Sends [edit] and reads the register again when it may have changed.
  Future<EditOutcome> send(RenewalEdit edit) async {
    locked = true;
    notice = null;
    final String asked = jsonEncode(edit.toJson()..remove('edit_id'));
    final RenewalEdit sent = edit.withId(
      _unconfirmed[asked]?.editId ?? edit.editId,
    );
    final String secret = '${edit.account}/${edit.secret}';
    try {
      final EditOutcome outcome = await api.editRenewal(sent);
      switch (outcome) {
        case EditNotConfirmed(spent: false):
          _unconfirmed[asked] = (secret: secret, editId: sent.editId);
        case EditSaved() || EditNotConfirmed():
          // What was asked of this secret before is not the same request.
          _unconfirmed.removeWhere((_, value) => value.secret == secret);
        case EditNotSaved():
      }
      notice = switch (outcome) {
        EditNotConfirmed() => RenewalNotice.notConfirmed,
        EditNotSaved(code: 'changed_meanwhile') =>
          RenewalNotice.changedMeanwhile,
        _ => null,
      };
      final bool stale = switch (outcome) {
        EditSaved() || EditNotConfirmed() => true,
        EditNotSaved(:final String? code) =>
          code == 'changed_meanwhile' || code == 'already_registered',
      };
      // The next edit must carry the version of now.
      if (stale) await reload();
      return outcome;
    } finally {
      locked = false;
    }
  }

  /// Drops what the server said, without telling: the screen is going.
  void forget() {
    _newest++;
    _started = false;
    data = null;
    failure = null;
    filter = DueFilter.all;
    notice = null;
    focusRow = null;
    _selected = null;
    _marks.clear();
    _items.clear();
    locked = false;
    written(false);
  }

  @override
  void dispose() {
    _newest++;
    super.dispose();
  }
}
