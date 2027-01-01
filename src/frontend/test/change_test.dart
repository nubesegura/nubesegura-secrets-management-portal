import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/api/api_client.dart';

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
    expect(find.text('Demo production - Production'), findsWidgets);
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
