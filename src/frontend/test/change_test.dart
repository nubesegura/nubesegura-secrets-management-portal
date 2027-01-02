import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/api/api_client.dart';
import 'package:secrets_portal/session/session.dart';

import 'support/fakes.dart';
import 'support/screens.dart';

const String unknown =
    'We could not confirm whether the secret changed. Check it before you try '
    'again.';

TextEditingController field(WidgetTester tester, String name) =>
    tester.widget<TextField>(find.byKey(ValueKey<String>(name))).controller!;

Future<Harness> written(WidgetTester tester, [Harness? harness]) async {
  final Harness h = harness ?? Harness();
  await open(tester, h);
  await openSecret(tester);
  await writeChange(tester);
  return h;
}

Future<void> send(WidgetTester tester) async {
  await tapText(tester, 'Review change');
  await tester.tap(find.text('Change secret'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the form offers three ways and checks before the review', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h);
    await openSecret(tester);
    expect(find.text('The current value is never shown.'), findsOneWidget);
    for (final String way in <String>['Plain text', 'Whole JSON', 'One key']) {
      expect(find.text(way), findsOneWidget);
    }

    await tapText(tester, 'Whole JSON');
    await write(tester, 'value', '{\n  "a": "x"\n  "b": "y"\n}');
    await write(tester, 'reason', 'too short');
    await tapText(tester, 'Review change');
    expect(
      find.text('The JSON is not valid: line 3, column 3.'),
      findsOneWidget,
    );
    expect(
      find.text('Write a reason of 10 to 500 characters.'),
      findsOneWidget,
    );

    await tapText(tester, 'One key');
    await write(tester, 'value', '');
    await tapText(tester, 'Review change');
    expect(find.text('Write the name of the key.'), findsOneWidget);
    expect(find.text('Write the new value.'), findsOneWidget);
    expect(find.text('Change this secret?'), findsNothing);
    expect(h.to('/api/changes'), isEmpty);
  });

  testWidgets('a change is reviewed, sent once and cleared', (
    WidgetTester tester,
  ) async {
    final Harness h = await written(tester);
    final TextEditingController value = field(tester, 'value');
    expect(h.guarded, isTrue);

    await tapText(tester, 'Review change');
    expect(
      find.text('Demo production - 210987654321 - Production'),
      findsWidgets,
    );
    expect(find.text('Change: One key: password'), findsOneWidget);
    expect(find.text('There is no second approval.'), findsOneWidget);
    // A double press.
    await tester.tap(find.text('Change secret'));
    await tester.tap(find.text('Change secret'));
    await tester.pumpAndSettle();

    expect(find.text('Secret changed'), findsOneWidget);
    expect(find.text('31 Dec 2026 15:04 UTC'), findsOneWidget);
    expect(find.textContaining('read the secret again'), findsOneWidget);
    final http.Request request = h.to('/api/changes').single;
    final Map<String, Object?> body =
        jsonDecode(request.body) as Map<String, Object?>;
    expect(
      jsonDecode(body['context']! as String),
      containsPair('user', '00000000-0000-4000-8000-000000000009'),
    );
    expect(h.sealed, <String>['FAKE-new-value']);
    expect(value.text, isEmpty);
    expect(h.guarded, isFalse);
    for (final http.Request r in h.requests) {
      expect('${r.url}${r.body}', isNot(contains('FAKE-new-value')));
    }
    expect('${h.browser.location}', isNot(contains('demo/app')));
    expect(h.browser.pending, isNull);

    await tapText(tester, 'Back to secrets');
    expect(h.to('/api/secrets'), hasLength(2));
  });

  testWidgets('the result leads to the history', (WidgetTester tester) async {
    final Harness h = await written(tester);
    await send(tester);
    await tapText(tester, 'View in history');

    expect(h.to('/api/history'), hasLength(1));
    expect(find.text('Filters'), findsOneWidget);
    expect(find.text('Rejected'), findsOneWidget);
  });

  testWidgets('without an answer the same body goes once more, then unknown', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..answers.addAll(<Future<http.Response> Function(String)>[
        (_) async => throw http.ClientException('lost'),
        (_) async => http.Response('', 504),
      ]);
    await written(tester, h);
    await send(tester);
    expect(find.text('Sending'), findsNothing);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();

    expect(find.text(unknown), findsOneWidget);
    expect(find.text('The secret did not change.'), findsNothing);
    final List<http.Request> sent = h.to('/api/changes').toList();
    expect(sent, hasLength(2));
    expect(sent[1].body, sent[0].body);
  });

  testWidgets('a refusal after a lost answer proves nothing', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..answers.addAll(<Future<http.Response> Function(String)>[
        (_) async => http.Response('', 502),
        Harness.error(503, 'not_recorded'),
      ]);
    await written(tester, h);
    await send(tester);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();

    expect(find.text(unknown), findsOneWidget);
    expect(find.text('The secret did not change.'), findsNothing);
  });

  testWidgets('a repeated request refused for access is unknown too', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..answers.addAll(<Future<http.Response> Function(String)>[
        (_) async => throw http.ClientException('lost'),
        Harness.error(403, 'no_access'),
      ]);
    await written(tester, h);
    await send(tester);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();

    expect(find.text(unknown), findsOneWidget);
    expect(find.text('The secret did not change.'), findsNothing);
    expect(find.text('Your user cannot change secrets.'), findsNothing);
  });

  testWidgets('a change refused for access reads the access again', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..answers.add(Harness.error(403, 'no_access'));
    await written(tester, h);
    await tapText(tester, 'Review change');
    h.access = 'none';
    await tester.tap(find.text('Change secret'));
    await tester.pumpAndSettle();

    expect(find.textContaining('no access to this portal'), findsOneWidget);
    expect(find.textContaining('demo/app'), findsNothing);
    expect(h.to('/api/session'), hasLength(2));
  });

  testWidgets('a text with half of a character is refused', (
    WidgetTester tester,
  ) async {
    final Harness h = await written(tester);
    field(tester, 'value').text = 'FAKE-\uD800';
    await tapText(tester, 'Review change');

    expect(find.textContaining('broken character'), findsOneWidget);
    expect(h.sealed, isEmpty);
  });

  final Map<String, Future<http.Response> Function(String)> unreadable =
      <String, Future<http.Response> Function(String)>{
        'a stored "unknown"': Harness.result('unknown', cause: 'not_confirmed'),
        'a result that is not known': Harness.result('done'),
        'the answer of another change': (_) =>
            Harness.result('changed')('00000000-0000-4000-8000-0000000000ff'),
      };
  for (final MapEntry<String, Future<http.Response> Function(String)> c
      in unreadable.entries) {
    testWidgets('${c.key} is shown as unknown', (WidgetTester tester) async {
      final Harness h = Harness()..answers.add(c.value);
      await written(tester, h);
      await send(tester);

      expect(find.text(unknown), findsOneWidget);
    });
  }

  testWidgets('a change still running is asked for once more', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..answers.add(Harness.result('unknown', cause: 'in_progress'));
    await written(tester, h);
    await send(tester);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();

    expect(find.text('Secret changed'), findsOneWidget);
    expect(h.to('/api/changes'), hasLength(2));
  });

  for (final int status in <int>[400, 413, 429]) {
    testWidgets('a $status to the repeated request proves nothing', (
      WidgetTester tester,
    ) async {
      final Harness h = Harness()
        ..answers.addAll(<Future<http.Response> Function(String)>[
          (_) async => http.Response('', 504),
          (_) async => http.Response('', status),
        ]);
      await written(tester, h);
      await send(tester);
      await tester.pump(ApiClient.retryWait);
      await tester.pumpAndSettle();

      expect(find.text(unknown), findsOneWidget);
    });
  }

  testWidgets('a session that cannot be renewed to repeat is unknown', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    h.answers.add((_) async {
      h
        ..now = h.now.add(const Duration(minutes: 5))
        ..refreshStatus = 503;
      throw http.ClientException('lost');
    });
    await written(tester, h);
    await send(tester);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();

    expect(find.text(unknown), findsOneWidget);
    expect(h.to('/api/changes'), hasLength(1));
  });

  /// Leaves the change sent and without an answer.
  Future<(Harness, Completer<http.Response>)> held(WidgetTester tester) async {
    final Completer<http.Response> answer = Completer<http.Response>();
    final Harness h = Harness()..answers.add((_) => answer.future);
    await written(tester, h);
    await tapText(tester, 'Review change');
    await tester.tap(find.text('Change secret'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    return (h, answer);
  }

  testWidgets('nothing leaves the review while it is sending', (
    WidgetTester tester,
  ) async {
    final (Harness h, Completer<http.Response> answer) = await held(tester);
    final GoRouter router = GoRouter.of(
      tester.element(find.text('Change this secret?')),
    );

    await tester.binding.handlePopRoute();
    for (final String path in <String>['/secrets', '/history']) {
      router.go(path);
      await tester.pump(const Duration(seconds: 1));
    }

    expect(find.text('Change this secret?'), findsOneWidget);
    expect(find.text('Leave without changing the secret?'), findsNothing);
    expect('${router.state.uri}', '/secrets/change');
    expect(h.to('/api/changes'), hasLength(1));

    answer.complete(http.Response('', 500));
    await tester.pumpAndSettle();
    expect(find.text(unknown), findsOneWidget);
  });

  const String mayBe = 'may or may not have been applied';

  testWidgets('time does not cut a change that is on its way', (
    WidgetTester tester,
  ) async {
    final (Harness h, Completer<http.Response> answer) = await held(tester);

    h.now = h.now.add(Session.lifetime);
    // The clock of the page, not past the limit of the request.
    for (final AppLifecycleState state in <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pump();
    expect(h.session.phase, SessionPhase.signedIn);

    h.browser.elsewhere!();
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining(mayBe), findsOneWidget);
    answer.complete(http.Response('', 500));
    await tester.pumpAndSettle();
  });

  testWidgets('a renewal refused before the repeat says it may be applied', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    h.answers.add((_) async {
      h
        ..now = h.now.add(const Duration(minutes: 5))
        ..refreshStatus = 400;
      throw http.ClientException('lost');
    });
    await written(tester, h);
    await send(tester);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();

    expect(find.textContaining('Your session ended.'), findsOneWidget);
    expect(find.textContaining(mayBe), findsOneWidget);
  });

  testWidgets('a 401 ends the session and nothing changed', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..answers.add((_) async => http.Response('', 401));
    await written(tester, h);
    await send(tester);

    expect(find.textContaining('Your session ended.'), findsOneWidget);
    expect(find.textContaining('The secret did not change.'), findsOneWidget);
    expect(find.textContaining(mayBe), findsNothing);
  });

  testWidgets('a hidden value cannot be copied or cut, and takes a paste', (
    WidgetTester tester,
  ) async {
    String clipboard = '';
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (MethodCall call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard =
              (call.arguments as Map<Object?, Object?>)['text']! as String;
        }
        return switch (call.method) {
          'Clipboard.getData' => <String, Object?>{'text': 'FAKE-pasted'},
          'Clipboard.hasStrings' => <String, Object?>{'value': true},
          _ => null,
        };
      },
    );
    final Harness h = await written(tester);
    final TextEditingController value = field(tester, 'value');
    final Finder input = find.byKey(const ValueKey<String>('value'));
    Future<void> control(LogicalKeyboardKey key) async {
      await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await tester.sendKeyEvent(key);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await tester.pumpAndSettle();
    }

    await tester.tap(input);
    await control(LogicalKeyboardKey.keyA);
    await control(LogicalKeyboardKey.keyC);
    await control(LogicalKeyboardKey.keyX);
    expect(clipboard, isEmpty);
    expect(value.text, 'FAKE-new-value');
    expect(h.copyBlocked, isTrue);

    tester
        .state<EditableTextState>(
          find.descendant(of: input, matching: find.byType(EditableText)),
        )
        .showToolbar();
    await tester.pumpAndSettle();
    expect(find.text('Paste'), findsOneWidget);
    for (final String action in <String>['Copy', 'Cut', 'Share']) {
      expect(find.text(action), findsNothing);
    }

    await control(LogicalKeyboardKey.keyV);
    expect(value.text, 'FAKE-pasted');

    await tester.tap(find.byTooltip('Show what I write'));
    await tester.pumpAndSettle();
    await tester.tap(input);
    await control(LogicalKeyboardKey.keyA);
    expect(h.copyBlocked, isFalse);
    await control(LogicalKeyboardKey.keyC);
    expect(clipboard, 'FAKE-pasted');
  });

  testWidgets('a failure before sending clears the value', (
    WidgetTester tester,
  ) async {
    final Harness h = await written(tester);
    final TextEditingController value = field(tester, 'value');
    h
      ..now = h.now.add(const Duration(minutes: 5))
      ..refreshStatus = 503;
    await send(tester);

    expect(find.text('The secret did not change.'), findsOneWidget);
    expect(value.text, isEmpty);
    expect(h.to('/api/changes'), isEmpty);
  });

  final Map<String, (Future<http.Response> Function(String), String)> refusals =
      <String, (Future<http.Response> Function(String), String)>{
        'a write that failed': (
          Harness.result('failed', cause: 'aws_error', notice: 'failed'),
          'AWS did not accept the change.',
        ),
        'a change meanwhile': (
          Harness.result('rejected', cause: 'changed_meanwhile'),
          'This secret changed after you opened it. Open it again.',
        ),
        'a record that is not possible': (
          Harness.error(503, 'not_recorded'),
          'The attempt could not be recorded, so nothing changed.',
        ),
      };
  for (final MapEntry<String, (Future<http.Response> Function(String), String)>
      c
      in refusals.entries) {
    testWidgets('${c.key} says that the secret did not change', (
      WidgetTester tester,
    ) async {
      final Harness h = Harness()..answers.add(c.value.$1);
      await written(tester, h);
      await send(tester);

      expect(find.text('The secret did not change.'), findsOneWidget);
      expect(find.text(c.value.$2), findsOneWidget);
      expect(
        find.text('The email for this attempt was not sent'),
        c.key == 'a write that failed' ? findsOneWidget : findsNothing,
      );
      expect(find.textContaining('Restore'), findsNothing);
      expect(h.to('/api/changes'), hasLength(1));
    });
  }

  testWidgets('a browser that cannot encrypt sends nothing', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..canEncrypt = false;
    await written(tester, h);
    await send(tester);

    expect(
      find.text('This browser cannot encrypt the value. Nothing was sent.'),
      findsOneWidget,
    );
    expect(h.to('/api/changes'), isEmpty);
    expect(field(tester, 'value').text, 'FAKE-new-value');
  });

  testWidgets('leaving with something written asks and clears', (
    WidgetTester tester,
  ) async {
    final Harness h = await written(tester);
    final TextEditingController value = field(tester, 'value');

    await tapText(tester, 'Cancel');
    await tapText(tester, 'Stay');
    expect(value.text, 'FAKE-new-value');

    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Sign out');
    expect(find.text('Leave without changing the secret?'), findsOneWidget);
    await tapText(tester, 'Stay');
    expect(h.to('/oauth2/revoke'), isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await tapText(tester, 'Leave');
    expect(find.text('demo/app/api'), findsOneWidget);
    expect(value.text, isEmpty);
    expect(h.guarded, isFalse);
  });

  testWidgets('the end of the session clears the value', (
    WidgetTester tester,
  ) async {
    final Harness h = await written(tester);
    final TextEditingController value = field(tester, 'value');

    h.browser.elsewhere!();
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('Your session ended.'), findsOneWidget);
    expect(value.text, isEmpty);
    expect(h.guarded, isFalse);
  });

  testWidgets('a secret that cannot be changed has no form', (
    WidgetTester tester,
  ) async {
    await open(tester, Harness()..whyNot = 'managed');
    await openSecret(tester);

    expect(
      find.text('Managed by another AWS service: not changeable here'),
      findsOneWidget,
    );
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a secret without value has no key to change', (
    WidgetTester tester,
  ) async {
    await open(tester, Harness()..expectedVersion = null);
    await openSecret(tester);

    expect(find.text('Whole JSON'), findsOneWidget);
    expect(find.text('One key'), findsNothing);
  });
}
