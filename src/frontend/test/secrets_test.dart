import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';
import 'support/screens.dart';

void main() {
  testWidgets('accounts are listed by name and marked', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h);
    expect(find.text('Choose an account'), findsOneWidget);
    expect(h.to('/api/secrets'), isEmpty);

    await chooseAccount(tester, 'Demo development - 123456789012');
    expect(find.text('Development'), findsOneWidget);
    await chooseAccount(tester);
    expect(find.text('Production'), findsOneWidget);
  });

  testWidgets('with no account connected there is nothing to choose', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..accounts = <Map<String, String>>[];
    await open(tester, h);
    expect(
      find.text('No account is connected to the portal yet.'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey<String>('account')), findsNothing);
    expect(find.text('Choose an account'), findsNothing);
    expect(h.to('/api/secrets'), isEmpty);
  });

  testWidgets('the list has description and date, and is searched by name', (
    WidgetTester tester,
  ) async {
    await open(tester, Harness());
    await chooseAccount(tester);
    expect(
      find.text('Demo database\nLast change (UTC) 30 Dec 2026 · 1 day ago'),
      findsOneWidget,
    );
    expect(
      find.text('Rotates automatically: not changeable here'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<ListTile>(
            find.byKey(const ValueKey<String>('demo/rds/main-AbCdEf')),
          )
          .onTap,
      isNull,
    );

    await tester.enterText(find.byType(TextFormField), 'API');
    await tester.pumpAndSettle();
    expect(find.text('demo/app/database'), findsNothing);
    expect(find.text('demo/app/api'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No secrets match your search.'), findsOneWidget);
  });

  testWidgets('an empty account, a partial list and practice say so', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..mode = 'practice'
      ..secrets = <Map<String, Object?>>[];
    await open(tester, h);
    expect(
      find.text('Practice secrets. No real account is connected.'),
      findsOneWidget,
    );
    await chooseAccount(tester);
    expect(
      find.textContaining('This account has no enabled secrets.'),
      findsOneWidget,
    );

    h
      ..complete = false
      ..secrets = <Map<String, Object?>>[
        secretRow('demo/app/api', 'Demo API', null),
      ];
    await chooseAccount(tester, 'Demo development - 123456789012');
    expect(find.textContaining('The list is partial.'), findsOneWidget);
    h.secrets = <Map<String, Object?>>[];
    await chooseAccount(tester);
    expect(find.textContaining('The list is partial.'), findsOneWidget);
    expect(find.text('No secrets match your search.'), findsNothing);
  });

  testWidgets('an account that does not answer is not an empty list', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..listStatus = 503;
    await open(tester, h);
    await chooseAccount(tester);
    expect(find.text('This account is not available now.'), findsOneWidget);
    expect(find.textContaining('no enabled secrets'), findsNothing);

    h.listStatus = 200;
    await tapText(tester, 'Try again');
    expect(find.text('demo/app/api'), findsOneWidget);
  });

  testWidgets('a later refusal of access clears the screen and the menu', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h);
    await chooseAccount(tester);

    h
      ..listStatus = 403
      ..access = 'none';
    await chooseAccount(tester, 'Demo development - 123456789012');

    expect(find.textContaining('no access to this portal'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('demo/app/api'), findsNothing);
    expect(h.to('/api/session'), hasLength(2));
  });

  testWidgets('a list that is loading or fails says so', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..listStatus = 500
      ..listGate = Completer<void>();
    await open(tester, h);
    await tester.tap(find.byKey(const ValueKey<String>('account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demo production - 210987654321').last);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    h.listGate!.complete();
    await tester.pumpAndSettle();
    expect(
      find.text('Something went wrong. Reference: ref-1234'),
      findsOneWidget,
    );
  });
}
