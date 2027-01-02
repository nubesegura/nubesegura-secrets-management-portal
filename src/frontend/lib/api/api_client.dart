import 'dart:convert';

import 'package:http/http.dart' as http;

import '../crypto/envelope.dart';
import '../session/session.dart';
import 'models.dart';
import 'renewal_models.dart';

enum ApiFailureKind {
  forbidden,
  tooManyRequests,
  accessNotVerified,
  accountNotAvailable,
  secretNotAvailable,
  historyNotAvailable,
  renewalsNotAvailable,
  unexpected,
}

class ApiFailure implements Exception {
  const ApiFailure(this.kind, {this.reference});

  final ApiFailureKind kind;
  final String? reference;
}

/// Where the last change stands when the session ends.
enum PendingChange {
  none,

  /// Sent, without an answer: it may be applied.
  inFlight,

  /// Refused before it was looked at.
  refused,

  /// The same two, for an edit of the register.
  editInFlight,
  editRefused,
}

/// Calls to the API of the same origin, with the ID token as bearer.
class ApiClient {
  ApiClient({required this.session, required this.client});

  static const Duration _timeout = Duration(seconds: 15);

  /// Longer than the 30 seconds after which the gateway gives up on a change.
  static const Duration changeTimeout = Duration(seconds: 35);
  static const Duration retryWait = Duration(seconds: 2);

  final Session session;
  final http.Client client;

  /// Read when the session ends while [change] runs.
  PendingChange get pending => _pending;
  PendingChange _pending = PendingChange.none;

  /// Called when a route other than the session refuses the access.
  void Function()? onAccessRefused;

  Future<SessionInfo> info() => _get('/api/session', SessionInfo.fromJson);

  /// With [check], the list is only read to mark the register: a refusal or an
  /// access that could not be verified stays a mark, and reads nothing again.
  Future<SecretList> secrets(String account, {bool check = false}) => _get(
    '/api/secrets',
    SecretList.fromJson,
    query: <String, String>{'account': account},
    quiet: check,
  );

  Future<RenewalList> renewals() => _get('/api/renewals', RenewalList.fromJson);

  Future<SecretForm> secretForm(String account, String secret) => _get(
    '/api/secret',
    SecretForm.fromJson,
    query: <String, String>{'account': account, 'secret': secret},
  );

  Future<HistoryPage> history(Map<String, String> query) => _get(
    '/api/history',
    HistoryPage.fromJson,
    query: query.isEmpty ? null : query,
  );

  /// Saves one edit of the register, repeated as a change is.
  Future<EditOutcome> editRenewal(RenewalEdit edit) async {
    try {
      return await _edit(edit);
    } finally {
      _pending = PendingChange.none;
    }
  }

  Future<EditOutcome> _edit(RenewalEdit edit) async {
    final Uri url = _url('/api/renewals');
    final String body = jsonEncode(edit.toJson());
    for (final bool first in <bool>[true, false]) {
      if (!first) await Future<void>.delayed(retryWait);
      final String token;
      try {
        token = await session.idToken(unattended: !first);
      } on SessionUnavailable {
        return first ? const EditNotSaved(null) : const EditNotConfirmed();
      }
      final http.Response? response = await _post(
        url,
        token,
        body,
        PendingChange.editInFlight,
      );
      if (first && response?.statusCode == 401) {
        _pending = PendingChange.editRefused;
        session.expire();
        throw const SessionEnded();
      }
      final int? status = response?.statusCode;
      if (response == null || status == 502 || status == 504) continue;
      if (status == 200) {
        return _saved(response, edit);
      }
      // Only the first answer proves that nothing was saved.
      return first ? _refusal(response) : const EditNotConfirmed();
    }
    return const EditNotConfirmed();
  }

  /// Saved only with the entry, which a removal does not have. Without it the
  /// identifier was already used and the entry is not there any more.
  EditOutcome _saved(http.Response response, RenewalEdit edit) {
    try {
      if (jsonDecode(utf8.decode(response.bodyBytes))
          case {'edit_id': final String id, 'entry': final Object? entry}
          when id == edit.editId) {
        return entry != null || edit.action == EditAction.remove
            ? const EditSaved()
            : const EditNotConfirmed(spent: true);
      }
    } on FormatException {
      // Not an answer of the function.
    }
    return const EditNotConfirmed();
  }

  EditOutcome _refusal(http.Response response) {
    final String? code = _errorCode(response);
    return switch (response.statusCode) {
      400 => EditNotSaved(code ?? 'bad_request'),
      403 => const EditNotSaved('no_access', checkAccess: true),
      404 || 409 => EditNotSaved(code),
      413 => const EditNotSaved('bad_request'),
      429 => const EditNotSaved('too_many_requests'),
      503
          when code == 'access_not_verified' ||
              code == 'account_not_available' ||
              code == 'not_recorded' =>
        EditNotSaved(code),
      _ => const EditNotConfirmed(),
    };
  }

  /// One try of a request that writes; null without an answer. Throws when the
  /// session ended meanwhile.
  Future<http.Response?> _post(
    Uri url,
    String token,
    String body,
    PendingChange sent,
  ) async {
    http.Response? response;
    _pending = sent;
    try {
      response = await client
          .post(
            url,
            headers: <String, String>{
              'Authorization': 'Bearer $token',
              'Content-Type': 'application/json',
            },
            body: body,
          )
          .timeout(changeTimeout);
    } on Exception {
      response = null;
    }
    if (session.phase != SessionPhase.signedIn) throw const SessionEnded();
    return response;
  }

  /// Sends one change. Without an answer the same body goes once more; after
  /// that, what happened is unknown.
  Future<ChangeOutcome> change(Envelope envelope, String changeId) async {
    try {
      return await _change(envelope, changeId);
    } finally {
      _pending = PendingChange.none;
    }
  }

  Future<ChangeOutcome> _change(Envelope envelope, String changeId) async {
    final Uri url = _url('/api/changes');
    final String body = jsonEncode(envelope.toJson());
    for (final bool first in <bool>[true, false]) {
      if (!first) await Future<void>.delayed(retryWait);
      final String token;
      try {
        // A repeat that cannot renew ends here and does not leave the page,
        // so the person reads that the change may be applied.
        token = await session.idToken(unattended: !first);
      } on SessionUnavailable {
        return first
            ? const ChangeOutcome.notChanged(null)
            : const ChangeOutcome.unknown();
      }
      final http.Response? response = await _post(
        url,
        token,
        body,
        PendingChange.inFlight,
      );
      if (first && response?.statusCode == 401) {
        _pending = PendingChange.refused;
        session.expire();
        throw const SessionEnded();
      }
      final ChangeOutcome? outcome = _outcome(response, changeId, first: first);
      if (outcome != null) return outcome;
    }
    return const ChangeOutcome.unknown();
  }

  /// Null when the same body may be sent again. A refusal only proves that
  /// nothing changed when it answers the first request.
  ChangeOutcome? _outcome(
    http.Response? response,
    String changeId, {
    required bool first,
  }) {
    final int? status = response?.statusCode;
    if (response == null || status == 502 || status == 504) return null;
    try {
      final Object? answer = jsonDecode(utf8.decode(response.bodyBytes));
      if (status == 200) {
        if (answer
            case {
                  'change_id': final String id,
                  'result': final String result,
                  'cause': final String? cause,
                  'time': final String time,
                  'notice': final String notice,
                } &&
                final Map<String, Object?> fields
            when id == changeId) {
          final DateTime at = DateTime.parse(time);
          final bool noticeFailed = notice != 'sent';
          return switch (result) {
            'changed' => ChangeOutcome.changed(
              at,
              noticeFailed: noticeFailed,
              renewal: ChangeRenewal.fromJson(fields['renewal']),
            ),
            'failed' || 'rejected' => ChangeOutcome.notChanged(
              cause,
              time: at,
              noticeFailed: noticeFailed,
            ),
            'unknown' when cause == 'in_progress' => null,
            _ => ChangeOutcome.unknown(time: at, noticeFailed: noticeFailed),
          };
        }
        return const ChangeOutcome.unknown();
      }
      if (first && status == 503) {
        if (answer case {'error': {'code': final String code}}
            when code == 'not_recorded' || code == 'access_not_verified') {
          return ChangeOutcome.notChanged(
            code,
            checkAccess: code == 'access_not_verified',
          );
        }
      }
    } on FormatException {
      // The gateway and the edge answer with bodies of their own.
    }
    // Also for the repeated request, whose result stays unknown.
    final bool refused =
        status == 403 || _errorCode(response) == 'access_not_verified';
    return switch (status) {
      400 when first => const ChangeOutcome.notChanged('bad_request'),
      403 when first => const ChangeOutcome.notChanged(
        'not_allowed',
        checkAccess: true,
      ),
      413 when first => const ChangeOutcome.notChanged('too_large'),
      429 when first => const ChangeOutcome.notChanged('too_many_requests'),
      _ => ChangeOutcome.unknown(checkAccess: refused),
    };
  }

  String? _errorCode(http.Response response) {
    try {
      return switch (jsonDecode(response.body)) {
        {'error': {'code': final String code}} => code,
        _ => null,
      };
    } on FormatException {
      return null;
    }
  }

  Uri _url(String path) => Uri.parse('${session.browser.location.origin}$path');

  Future<T> _get<T>(
    String path,
    T Function(Object?) parse, {
    Map<String, String>? query,
    bool quiet = false,
  }) async {
    final Uri url = _url(path).replace(queryParameters: query);
    try {
      http.Response response = await _send(url, await session.idToken());
      if (response.statusCode == 401 && !session.justSignedIn) {
        response = await _send(url, await session.renew());
      }
      // An answer that arrives after the session ended is not shown.
      if (session.phase != SessionPhase.signedIn) throw const SessionEnded();
      return switch (response.statusCode) {
        200 => parse(jsonDecode(utf8.decode(response.bodyBytes))),
        401 => _rejected(),
        403 => throw const ApiFailure(ApiFailureKind.forbidden),
        429 => throw const ApiFailure(ApiFailureKind.tooManyRequests),
        _ => throw _failure(response),
      };
    } on ApiFailure catch (failure) {
      if (path != '/api/session' &&
          !quiet &&
          (failure.kind == ApiFailureKind.forbidden ||
              failure.kind == ApiFailureKind.accessNotVerified)) {
        onAccessRefused?.call();
      }
      rethrow;
    } on SessionEnded {
      rethrow;
    } on Exception {
      throw const ApiFailure(ApiFailureKind.unexpected);
    }
  }

  Future<http.Response> _send(Uri url, String token) {
    return client
        .get(url, headers: <String, String>{'Authorization': 'Bearer $token'})
        .timeout(_timeout);
  }

  Never _rejected() {
    session.reject();
    throw const SessionEnded();
  }

  ApiFailure _failure(http.Response response) {
    try {
      if (jsonDecode(response.body) case {
        'error': {'code': final String code, 'reference': final String ref},
      }) {
        return switch (code) {
          'access_not_verified' => const ApiFailure(
            ApiFailureKind.accessNotVerified,
          ),
          'account_not_available' => const ApiFailure(
            ApiFailureKind.accountNotAvailable,
          ),
          'secret_not_available' => const ApiFailure(
            ApiFailureKind.secretNotAvailable,
          ),
          'history_not_available' => const ApiFailure(
            ApiFailureKind.historyNotAvailable,
          ),
          'renewals_not_available' => const ApiFailure(
            ApiFailureKind.renewalsNotAvailable,
          ),
          _ => ApiFailure(ApiFailureKind.unexpected, reference: ref),
        };
      }
    } on FormatException {
      // Not an answer of a function.
    }
    return const ApiFailure(ApiFailureKind.unexpected);
  }
}
