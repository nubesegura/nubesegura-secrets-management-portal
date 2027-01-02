import 'dart:async';

import 'package:flutter/foundation.dart';

import '../session/session.dart';
import 'api_client.dart';
import 'models.dart';

/// What the records must meet. It lives in memory only, never in the address.
@immutable
class HistoryFilters {
  const HistoryFilters({
    this.from,
    this.to,
    this.account,
    this.secret = '',
    this.person = '',
    this.result,
    this.type,
  });

  final DateTime? from;
  final DateTime? to;
  final String? account;
  final String secret;
  final String person;
  final RecordResult? result;

  /// Only one kind of record.
  final RecordKind? type;

  /// How many filters are set.
  int get active => <bool>[
    from != null || to != null,
    account != null,
    secret.isNotEmpty,
    person.isNotEmpty,
    result != null,
    type != null,
  ].where((bool set) => set).length;

  Map<String, String> toQuery() => <String, String>{
    if (from != null) 'from': _day(from!),
    if (to != null) 'to': _day(to!),
    'account': ?account,
    if (secret.isNotEmpty) 'secret': secret,
    if (person.isNotEmpty) 'person': person,
    if (result != null) 'result': result!.name,
    'type': ?switch (type) {
      null => null,
      RecordKind.change => 'changes',
      RecordKind.renewal => 'renewals',
    },
  };

  static String _day(DateTime day) => day.toIso8601String().substring(0, 10);
}

/// The records shown, page after page, and the one that is open.
class HistoryBrowser extends ChangeNotifier {
  HistoryBrowser(this.api);

  /// Typing asks once it stops.
  static const Duration typingPause = Duration(milliseconds: 500);

  final ApiClient api;
  HistoryFilters filters = const HistoryFilters();
  final List<HistoryRecord> records = <HistoryRecord>[];
  HistoryRecord? get selected => _selected;
  HistoryRecord? _selected;

  /// Where the list was scrolled to.
  double offset = 0;

  /// Advances when the filters are cleared, so the fields are drawn again.
  int cleared = 0;

  bool loading = false;
  ApiFailure? failure;

  /// Null until a page arrives.
  DateTime? searchedUntil;
  String? _next;
  bool _started = false;
  int _newest = 0;
  Timer? _typing;

  bool get hasOlder => _next != null;

  void open(HistoryRecord? record) {
    if (identical(record, _selected)) return;
    _selected = record;
    notifyListeners();
  }

  /// Loads the first page, unless it is there.
  void start() {
    if (!_started) unawaited(reload());
  }

  Future<void> reload() {
    forget();
    _started = true;
    return _load(null);
  }

  /// The next page, or the same one after a failure.
  Future<void> older() => _load(_next);

  void filter(HistoryFilters chosen) {
    _typing?.cancel();
    filters = chosen;
    unawaited(reload());
  }

  void type({String? secret, String? person}) {
    filters = HistoryFilters(
      from: filters.from,
      to: filters.to,
      account: filters.account,
      secret: secret ?? filters.secret,
      person: person ?? filters.person,
      result: filters.result,
      type: filters.type,
    );
    _typing?.cancel();
    // What is on screen no longer meets the filters.
    forget();
    _typing = Timer(typingPause, () => unawaited(reload()));
    notifyListeners();
  }

  void clearFilters() {
    cleared++;
    filter(const HistoryFilters());
  }

  /// Drops what the server said, without telling: the screen is going.
  void forget() {
    _newest++;
    _started = false;
    records.clear();
    _selected = null;
    searchedUntil = null;
    _next = null;
    offset = 0;
    loading = false;
    failure = null;
  }

  Future<void> _load(String? cursor) async {
    final int request = ++_newest;
    loading = true;
    failure = null;
    notifyListeners();
    try {
      final HistoryPage page = await api.history(<String, String>{
        ...filters.toQuery(),
        'cursor': ?cursor,
      });
      if (request != _newest) return;
      records.addAll(page.records);
      searchedUntil = page.searchedUntil;
      _next = page.next;
    } on ApiFailure catch (error) {
      // A refusal of access drops the request while the access is read again.
      // The screen then shows it: asking again on its own could never end.
      final bool refused =
          (error.kind == ApiFailureKind.forbidden ||
              error.kind == ApiFailureKind.accessNotVerified) &&
          !_started &&
          _newest == request + 1;
      if (refused) {
        _started = true;
      } else if (request != _newest) {
        return;
      }
      failure = error;
    } on SessionEnded {
      // The page is leaving or shows the login screens.
      return;
    }
    loading = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _typing?.cancel();
    _newest++;
    super.dispose();
  }
}
