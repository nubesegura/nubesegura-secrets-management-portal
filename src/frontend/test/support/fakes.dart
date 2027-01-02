import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/api/api_client.dart';
import 'package:secrets_portal/app/app.dart';
import 'package:secrets_portal/config/app_config.dart';
import 'package:secrets_portal/crypto/envelope.dart';
import 'package:secrets_portal/session/browser.dart';
import 'package:secrets_portal/session/session.dart';

const String site = 'https://portal.example.com';

class FakeBrowser implements Browser {
  FakeBrowser([String address = '$site/']) : location = Uri.parse(address);

  @override
  Uri location;
  String? pending;
  Uri? left;
  int announced = 0;
  void Function()? elsewhere;

  @override
  void replaceAddress(Uri address) => location = address;

  @override
  void leaveTo(Uri address) => left = address;

  @override
  String? readPending() => pending;

  @override
  void writePending(String value) => pending = value;

  @override
  void clearPending() => pending = null;

  @override
  void announceSignOut() => announced++;

  @override
  void onSignOutElsewhere(void Function() listener) => elsewhere = listener;
}

/// A page of `GET /api/history`.
Map<String, Object?> historyPage(
  List<Map<String, Object?>> records, {
  String? next,
}) => <String, Object?>{
  'records': records,
  'searched_until': '2026-12-01T00:00:00Z',
  'next': next,
};

/// A record of the history, with fake names.
Map<String, Object?> historyRow(
  int number,
  String? result, {
  String? cause,
  int day = 31,
  int minute = 0,
  String notice = 'sent',
  String reason = 'Monthly change of the demo password',
}) => <String, Object?>{
  'change_id': '00000000-0000-4000-8000-00000000000$number',
  'time': '2026-12-${day}T15:0$minute:05Z',
  'user_name': 'demo.user',
  'account': 'production',
  'environment': 'production',
  'secret': 'demo/app/database',
  'way': 'key',
  'key_name': 'password',
  'reason': reason,
  'result': result,
  'cause': cause,
  'notice': notice,
  'practice': false,
};

/// The day of the server, on purpose not the day of the clock of the harness.
const String serverToday = '2027-01-02';

/// A day that is [days] after the one of the server.
String dayFromToday(int days) =>
    DateTime.parse('${serverToday}T00:00:00Z')
        .add(Duration(days: days))
        .toIso8601String()
        .substring(0, 10);

/// An entry of `GET /api/renewals`, with fake names.
Map<String, Object?> renewalRow(
  String name,
  int daysLeft, {
  String account = 'production',
  int period = 90,
}) => <String, Object?>{
  'account': account,
  'account_name': switch (account) {
    'production' => 'Demo production',
    'develop' => 'Demo development',
    _ => 'Demo legacy',
  },
  'environment': account == 'develop' ? 'development' : 'production',
  'secret': '$name-AbCdEf',
  'name': name,
  'period_days': period,
  'next_date': dayFromToday(daysLeft),
  'days_left': daysLeft,
  'start_day': dayFromToday(daysLeft - period),
  'version': '00000000-0000-4000-8000-000000000001',
  'edited_by': 'demo.user',
  'edited_at': '2026-10-16T09:12:00Z',
};

/// An edit of the register, as `GET /api/history` tells it.
Map<String, Object?> editRow(
  int number,
  String action, {
  String? reason = 'The vendor moved the date',
  int? periodBefore = 90,
  int? periodAfter = 60,
  String? dateBefore = '2027-01-14',
  String? dateAfter = '2027-03-03',
}) => <String, Object?>{
  'kind': 'renewal',
  'change_id': '00000000-0000-4000-8000-00000000001$number',
  'time': '2026-12-31T09:1$number:00Z',
  'user_name': 'demo.user',
  'account': 'develop',
  'environment': 'development',
  'secret': 'demo/app/api',
  'reason': reason,
  'way': null,
  'key_name': null,
  'result': null,
  'cause': null,
  'notice': 'not_confirmed',
  'practice': false,
  'action': action,
  'period_before': periodBefore,
  'period_after': periodAfter,
  'date_before': dateBefore,
  'date_after': dateAfter,
};

/// A row of `GET /api/secrets`.
Map<String, Object?> secretRow(
  String name,
  String description,
  String? changed, {
  String? whyNot,
}) => <String, Object?>{
  'secret': '$name-AbCdEf',
  'name': name,
  'description': description,
  'last_changed': changed,
  'changeable': whyNot == null,
  'why_not': whyNot,
};

/// Login service and the API of `docs/openapi.yaml`, in memory.
class Harness {
  Harness({String address = '$site/', this.access = 'secops'})
    : browser = FakeBrowser(address);

  final FakeBrowser browser;
  String access;
  int status = 200;
  String errorCode = 'internal_error';
  int refreshStatus = 200;

  /// A nonce other than the one of the login, when set.
  String? nonce;

  /// While set, the answers of the token and session routes wait for it.
  Completer<void>? gate;
  DateTime now = DateTime.utc(2027);
  final List<http.Request> requests = <http.Request>[];

  late final http.Client client = MockClient(_handle);
  late final Session session = Session(
    config: AppConfig(
      loginBase: Uri.parse('https://login.example.com'),
      clientId: 'example-client-id',
    ),
    browser: browser,
    client: client,
    now: () => now,
  );
  late final ApiClient api = ApiClient(session: session, client: client);

  String mode = 'none';
  bool canEncrypt = true;
  bool complete = true;
  List<Map<String, String>> accounts = <Map<String, String>>[
    <String, String>{
      'slug': 'develop',
      'name': 'Demo development',
      'environment': 'development',
      'account_id': '123456789012',
    },
    <String, String>{
      'slug': 'production',
      'name': 'Demo production',
      'environment': 'production',
      'account_id': '210987654321',
    },
  ];
  List<Map<String, Object?>> secrets = <Map<String, Object?>>[
    secretRow('demo/app/database', 'Demo database', '2026-12-30T09:12:00Z'),
    secretRow('demo/app/api', 'Demo API', '2026-12-12T11:00:00Z'),
    secretRow('demo/rds/main', 'Demo cluster', null, whyNot: 'rotates'),
  ];
  int listStatus = 200;

  /// Answers to `GET /api/history`, used in order; then the last page again.
  List<Map<String, Object?>> pages = <Map<String, Object?>>[
    historyPage(<Map<String, Object?>>[
      historyRow(1, 'changed', minute: 4),
      historyRow(
        2,
        'rejected',
        cause: 'changed_meanwhile',
        minute: 2,
        notice: 'failed',
      ),
      historyRow(3, 'unknown', cause: 'not_confirmed', day: 30),
      historyRow(4, 'failed', cause: 'aws_error', day: 29),
    ]),
  ];
  int historyStatus = 200;
  Completer<void>? historyGate;
  Completer<void>? listGate;
  String? whyNot;
  String? expectedVersion = '00000000-0000-4000-8000-000000000002';

  /// Whether the browser was asked to confirm before leaving the page.
  bool guarded = false;

  /// Whether the browser was asked to copy nothing.
  bool copyBlocked = false;

  /// The values handed to the encryption, which never leave it in the clear.
  final List<String> sealed = <String>[];

  /// Answers to `POST /api/changes`, used in order; then "changed".
  final List<Future<http.Response> Function(String changeId)> answers =
      <Future<http.Response> Function(String)>[];

  /// The entries of `GET /api/renewals`.
  List<Map<String, Object?>> renewals = <Map<String, Object?>>[
    renewalRow('demo/app/database', -3),
    renewalRow('demo/app/api', 12, period: 30),
  ];
  bool renewalsComplete = true;
  int renewalsStatus = 200;
  Completer<void>? renewalsGate;

  /// What `GET /api/secrets` says of one account, when it is not [secrets].
  final Map<String, List<Map<String, Object?>>> secretsOf =
      <String, List<Map<String, Object?>>>{};
  final Map<String, int> listStatusOf = <String, int>{};

  /// Answers to `POST /api/renewals`, used in order; then "saved".
  final List<Future<http.Response> Function(Map<String, Object?> edit)>
  editAnswers = <Future<http.Response> Function(Map<String, Object?>)>[];

  /// The bodies of the edits, as they were sent.
  List<Map<String, Object?>> get edits => <Map<String, Object?>>[
    for (final http.Request r in to('/api/renewals'))
      if (r.method == 'POST') jsonDecode(r.body) as Map<String, Object?>,
  ];

  Widget app([ThemeMode mode = ThemeMode.light]) => PortalApp(
    session: session,
    api: api,
    seal: _seal,
    guard: ({required bool ask}) => guarded = ask,
    clipboard: ({required bool block}) => copyBlocked = block,
    themeMode: mode,
    clock: () => now,
  );

  Future<Envelope> _seal({
    required String context,
    required String value,
    required String publicKey,
  }) async {
    if (!canEncrypt) throw const CannotEncrypt();
    sealed.add(value);
    return Envelope(
      context: context,
      wrappedKey: 'wrapped',
      iv: 'iv',
      ciphertext: 'ciphertext',
    );
  }

  /// An answer of `POST /api/changes`.
  static Future<http.Response> Function(String) result(
    String result, {
    String? cause,
    String notice = 'sent',
    Object? renewal,
  }) =>
      (String changeId) async => http.Response(
        jsonEncode(<String, Object?>{
          'renewal': ?renewal,
          'change_id': changeId,
          'result': result,
          'cause': cause,
          'time': '2026-12-31T15:04:05Z',
          'notice': notice,
        }),
        200,
      );

  /// A saved answer of `POST /api/renewals`.
  Future<http.Response> saved(Map<String, Object?> edit) async =>
      _json(<String, Object?>{
        'edit_id': edit['edit_id'],
        'entry': edit['action'] == 'remove'
            ? null
            : renewalRow('demo/app/database', 90),
      });

  /// An error of a function.
  static Future<http.Response> Function(String) error(
    int status,
    String code,
  ) =>
      (_) async => http.Response(
        jsonEncode(<String, Object?>{
          'error': <String, String>{'code': code, 'reference': 'ref-1234'},
        }),
        status,
      );

  Iterable<http.Request> to(String path) =>
      requests.where((http.Request r) => r.url.path == path);

  /// Starts the session, leaves for the login and comes back from it.
  Future<void> signedIn([String path = '/secrets']) async {
    browser.location = Uri.parse('$site/#$path');
    await session.start();
    await completeLogin();
  }

  Future<void> completeLogin() async {
    final String state = browser.left!.queryParameters['state']!;
    browser.location = Uri.parse('$site/?code=abc&state=$state');
    await session.start();
  }

  Future<http.Response> _handle(http.Request request) async {
    requests.add(request);
    switch (request.url.path) {
      case '/oauth2/token':
        await gate?.future;
        final bool refresh =
            request.bodyFields['grant_type'] == 'refresh_token';
        if (refresh && refreshStatus != 200) {
          return http.Response('{}', refreshStatus);
        }
        final String claims = base64Url.encode(
          utf8.encode(
            jsonEncode(<String, Object?>{
              'nonce': nonce ?? browser.left!.queryParameters['nonce'],
              'cognito:username': 'IdentityCenter_demo.user',
              'sub': '00000000-0000-4000-8000-000000000009',
            }),
          ),
        );
        return _json(<String, Object?>{
          'id_token': 'header.$claims.signature',
          'expires_in': 300,
          if (!refresh) 'refresh_token': 'refresh-1',
        });
      case '/api/session':
        await gate?.future;
        if (status != 200) {
          return _json(<String, Object?>{
            'error': <String, String>{
              'code': errorCode,
              'reference': 'ref-1234',
            },
          }, status);
        }
        return _json(<String, Object?>{
          'user_name': 'demo.user',
          'access': access,
          'mode': mode,
          'accounts': accounts,
        });
      case '/api/secrets':
        await listGate?.future;
        final String account = request.url.queryParameters['account']!;
        final int answer = listStatusOf[account] ?? listStatus;
        if (answer != 200) {
          return error(
            answer,
            answer == 503
                ? 'account_not_available'
                : answer == 403
                ? 'no_access'
                : 'internal_error',
          )('');
        }
        return _json(<String, Object?>{
          'account': request.url.queryParameters['account'],
          'complete': complete,
          'secrets': secretsOf[account] ?? secrets,
        });
      case '/api/secret':
        return _json(<String, Object?>{
          'account': request.url.queryParameters['account'],
          'secret': request.url.queryParameters['secret'],
          'name': 'demo/app/database',
          'changeable': whyNot == null,
          'why_not': whyNot,
          'expected_version': expectedVersion,
          'key_id': '00000000-0000-4000-8000-000000000003',
          'public_key': 'cHVibGlj',
        });
      case '/api/renewals':
        if (request.method == 'POST') {
          final Map<String, Object?> edit =
              jsonDecode(request.body) as Map<String, Object?>;
          return editAnswers.isEmpty
              ? saved(edit)
              : editAnswers.removeAt(0)(edit);
        }
        await renewalsGate?.future;
        if (renewalsStatus != 200) {
          return error(renewalsStatus, 'renewals_not_available')('');
        }
        return _json(<String, Object?>{
          'today': serverToday,
          'complete': renewalsComplete,
          'entries': renewals,
        });
      case '/api/history':
        await historyGate?.future;
        if (historyStatus != 200) {
          return error(
            historyStatus,
            historyStatus == 503 ? 'history_not_available' : 'no_access',
          )('');
        }
        return _json(pages.length > 1 ? pages.removeAt(0) : pages.first);
      case '/api/changes':
        final Map<String, Object?> body =
            jsonDecode(request.body) as Map<String, Object?>;
        final Map<String, Object?> context =
            jsonDecode(body['context']! as String) as Map<String, Object?>;
        final String id = context['change_id']! as String;
        return answers.isEmpty
            ? result('changed')(id)
            : answers.removeAt(0)(id);
      default:
        return http.Response('', 200);
    }
  }

  http.Response _json(Object body, [int status = 200]) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status);
}
