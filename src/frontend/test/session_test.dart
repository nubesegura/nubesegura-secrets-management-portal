import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/session/pkce.dart';
import 'package:secrets_portal/session/session.dart';

import 'support/fakes.dart';

void main() {
  test('without a session the page goes to Identity Center', () async {
    final Harness h = Harness(
      address: '$site/#/history?person=demo&secret=demo/app',
    );
    await h.session.start();

    final Uri authorize = h.browser.left!;
    expect(authorize.path, '/oauth2/authorize');
    expect(authorize.queryParameters['identity_provider'], 'IdentityCenter');
    expect(authorize.queryParameters['code_challenge_method'], 'S256');
    expect(h.browser.pending, isNot(contains('demo')));
    expect(h.requests, isEmpty);

    await h.completeLogin();
    expect(
      codeChallenge(h.to('/oauth2/token').single.bodyFields['code_verifier']!),
      authorize.queryParameters['code_challenge'],
    );
    expect(h.session.userName, 'demo.user');
    expect('${h.browser.location}', '$site/#/history');
    expect(h.browser.pending, isNull);
  });

  test('a wrong state fails the login without asking for tokens', () async {
    final Harness h = Harness();
    await h.session.start();
    h.browser.location = Uri.parse('$site/?code=abc&state=other');
    await h.session.start();

    expect(h.session.phase, SessionPhase.loginFailed);
    expect(h.requests, isEmpty);
  });

  test('sign out revokes and forgets the tokens', () async {
    final Harness h = Harness();
    await h.signedIn();

    await h.session.signOut();

    expect(h.to('/oauth2/revoke').single.bodyFields['token'], 'refresh-1');
    expect(h.session.holdsTokens, isFalse);
    expect(h.browser.left!.path, '/logout');
    expect(h.browser.announced, 1);
  });

  test('a session that cannot be renewed logs in again', () async {
    final Harness h = Harness();
    await h.signedIn('/history');
    h.now = h.now.add(const Duration(minutes: 5));
    h.refreshStatus = 400;

    await expectLater(h.api.info(), throwsA(isA<SessionEnded>()));

    expect(h.browser.left!.path, '/oauth2/authorize');
    expect(h.browser.pending, contains('"return":"/history"'));
  });

  test('a new token that the API rejects ends without a loop', () async {
    final Harness h = Harness();
    await h.signedIn();
    h.status = 401;

    await expectLater(h.api.info(), throwsA(isA<SessionEnded>()));

    expect(h.session.phase, SessionPhase.loginFailed);
    expect(h.to('/api/session'), hasLength(1));
  });

  test('the code challenge is the one of RFC 7636, appendix B', () {
    expect(
      codeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test('every login has its own state, nonce and verifier', () {
    final Harness h = Harness();
    final Set<Object?> values = <Object?>{};
    for (int login = 0; login < 2; login++) {
      h.session.signIn();
      final Map<String, Object?> pending =
          jsonDecode(h.browser.pending!) as Map<String, Object?>;
      values.addAll(<Object?>[
        pending['state'],
        pending['nonce'],
        pending['verifier'],
      ]);
    }

    expect(values, hasLength(6));
    expect(values, everyElement(hasLength(43)));
  });

  test('a token with another nonce is refused and revoked', () async {
    final Harness h = Harness()..nonce = 'another';
    await h.signedIn();

    expect(h.session.phase, SessionPhase.loginFailed);
    expect(h.session.holdsTokens, isFalse);
    expect(h.to('/oauth2/revoke').single.bodyFields['token'], 'refresh-1');
  });

  final Map<String, void Function(Harness)> endings =
      <String, void Function(Harness)>{
        'a sign out in another tab': (Harness h) => h.browser.elsewhere!(),
        'a rejected token': (Harness h) => h.session.reject(),
      };
  for (final MapEntry<String, void Function(Harness)> end in endings.entries) {
    test('${end.key} forgets and revokes the tokens', () async {
      final Harness h = Harness();
      await h.signedIn();

      end.value(h);
      await pumpEventQueue();

      expect(h.session.holdsTokens, isFalse);
      expect(h.to('/oauth2/revoke').single.bodyFields['token'], 'refresh-1');
    });
  }

  test('tokens that arrive after the end are revoked, not used', () async {
    final Harness h = Harness(address: '$site/?code=abc&state=s');
    h.browser.pending = '{"state":"s","nonce":"n","verifier":"v"}';
    h
      ..nonce = 'n'
      ..gate = Completer<void>();
    final Future<void> login = h.session.start();

    h.browser.elsewhere!();
    h.gate!.complete();
    await login;

    expect(h.session.phase, SessionPhase.ended);
    expect(h.session.holdsTokens, isFalse);
    expect(h.to('/oauth2/revoke').single.bodyFields['token'], 'refresh-1');
  });

  test('an answer of the API that arrives after the end is dropped', () async {
    final Harness h = Harness();
    await h.signedIn();
    h.gate = Completer<void>();
    final Future<void> answer = expectLater(
      h.api.info(),
      throwsA(isA<SessionEnded>()),
    );
    await pumpEventQueue();

    h.browser.elsewhere!();
    h.gate!.complete();

    await answer;
  });

  test('loading "Signed out" again starts no login', () async {
    final Harness h = Harness(address: '$site/#/signed-out');
    await h.session.start();

    expect(h.session.phase, SessionPhase.signedOut);
    expect(h.browser.left, isNull);
  });
}
