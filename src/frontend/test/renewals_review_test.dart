import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';
import 'support/renewal_screens.dart';
import 'support/screens.dart';

const String reason = 'The vendor moved the date';

GoRouter routerOf(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).last));

String at(WidgetTester tester) => routerOf(tester).state.uri.toString();

/// What the back button of the browser does.
Future<void> browserBack(WidgetTester tester, String to) async {
  await routerOf(tester).routeInformationProvider
  // ignore: invalid_use_of_protected_member
  .didPushRouteInformation(RouteInformation(uri: Uri.parse(to)));
  await tester.pump();
}

Future<void> openRemove(WidgetTester tester, Harness h) async {
  await openRenewals(tester, h);
  await tapText(tester, 'demo/app/database');
  await tapText(tester, 'Remove');
  await write(tester, 'reason', reason);
}

Future<void> confirmRemove(WidgetTester tester) async {
  await tester.tap(find.widgetWithText(FilledButton, 'Remove').last);
  await tester.pump();
}

Future<void> openEdit(WidgetTester tester, Harness h) async {
  await openRenewals(tester, h);
  await tapText(tester, 'demo/app/database');
  await tapText(tester, 'Edit');
}

Future<void> register(WidgetTester tester) async {
  await tapText(tester, 'Register secret');
  await chooseAccount(tester);
  await tester.tap(find.byKey(const ValueKey<String>('secret')));
  await tester.pumpAndSettle();
  await tapText(tester, 'demo/app/api');
  await tapText(tester, 'Save');
}

void main() {
  testWidgets('a refusal of the automatic check is only a mark', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..listStatus = 403;
    await openRenewals(tester, h);

    expect(find.text('Could not be checked'), findsNWidgets(2));
    expect(h.to('/api/secrets'), hasLength(1));
    expect(h.to('/api/session'), hasLength(1));
    expect(h.to('/api/renewals'), hasLength(1));
  });

  testWidgets('a reading that fails after an edit still says what happened', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'next date', dayFromToday(5));
    await write(tester, 'reason', reason);
    h.editAnswers.add((_) {
      h.renewalsStatus = 503;
      return Harness.error(503, 'not_confirmed')('');
    });
    await tapText(tester, 'Save');

    expect(find.text('The register is not available now.'), findsOneWidget);
    expect(find.textContaining('It could not be confirmed.'), findsOneWidget);
  });

  testWidgets('a 200 without the entry is never "saved", and its id is spent', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..renewals = <Map<String, Object?>>[];
    await openRenewals(tester, h);
    h.editAnswers.add(
      (Map<String, Object?> edit) async =>
          http.Response('{"edit_id":"${edit['edit_id']}","entry":null}', 200),
    );
    await register(tester);

    expect(find.text('Renewal saved'), findsNothing);
    expect(find.textContaining('It could not be confirmed.'), findsOneWidget);
    await register(tester);
    expect(h.edits.last['edit_id'], isNot(h.edits.first['edit_id']));
    expect(find.text('Renewal saved'), findsOneWidget);
  });

  testWidgets('a saved edit forgets the unconfirmed ones of its secret', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..renewals = <Map<String, Object?>>[];
    await openRenewals(tester, h);
    h.editAnswers.add((_) => Harness.error(503, 'not_confirmed')(''));
    await register(tester);
    // Another period is another request, and this one is saved.
    await tapText(tester, 'Register secret');
    await chooseAccount(tester);
    await tester.tap(find.byKey(const ValueKey<String>('secret')));
    await tester.pumpAndSettle();
    await tapText(tester, 'demo/app/api');
    await tapText(tester, '30');
    await tapText(tester, 'Save');
    await register(tester);

    expect(h.edits.last['edit_id'], isNot(h.edits.first['edit_id']));
  });

  testWidgets('an Auditor sees that an account is not connected', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness(access: 'auditor')
      ..renewals = <Map<String, Object?>>[
        renewalRow('demo/app/old', -3, account: 'legacy'),
      ];
    await openRenewals(tester, h);

    expect(find.text('Account not connected'), findsOneWidget);
    expect(h.to('/api/secrets'), isEmpty);
  });

  testWidgets('a row far down stays in view when its entry opens', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..renewals = <Map<String, Object?>>[
        for (int i = 0; i < 40; i++) renewalRow('demo/app/number$i', i),
      ];
    await openRenewals(tester, h);
    await tester.ensureVisible(find.text('demo/app/number30'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('demo/app/number30'));
    await tester.pumpAndSettle();

    // The row of the list, beside the name in the panel.
    final Finder row = find.text('demo/app/number30').first;
    expect(tester.getTopLeft(row).dy, inInclusiveRange(56, 800));
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.text('demo/app/number30')).dy,
      inInclusiveRange(56, 800),
    );
  });

  testWidgets('the period already chosen keeps a date written by hand', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'next date', '1 Jun 2027');
    await tester.tap(find.widgetWithText(ChoiceChip, '90'));
    await tester.pumpAndSettle();

    expect(find.text('1 Jun 2027'), findsOneWidget);
  });

  testWidgets('a date that cannot be read is not one out of range', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'reason', reason);
    await write(tester, 'next date', '2/4/2027');
    await tapText(tester, 'Save');
    expect(
      find.text('Write the date as 2 Apr 2027 or 2027-04-02.'),
      findsOneWidget,
    );

    await write(tester, 'next date', '2 april 2027');
    await tapText(tester, 'Save');
    expect(h.edits.single['next_date'], '2027-04-02');
  });

  testWidgets('the back button of the browser closes the Remove dialog', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRemove(tester, h);
    await browserBack(tester, '/renewals');
    await tester.pumpAndSettle();

    expect(find.byType(AlertDialog), findsNothing);
    expect(at(tester), '/renewals');
    expect(h.edits, isEmpty);
    expect(h.guarded, isFalse);
  });

  testWidgets('while a removal is on its way, back does not leave', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    final Completer<http.Response> answer = Completer<http.Response>();
    h.editAnswers.add((_) => answer.future);
    await openRemove(tester, h);
    await confirmRemove(tester);
    await browserBack(tester, '/history');
    await tester.pump(const Duration(seconds: 1));

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(h.to('/api/history'), isEmpty);
    answer.complete(await Harness.error(503, 'not_confirmed')(''));
    await tester.pumpAndSettle();
    expect(at(tester), startsWith('/renewals'));
  });

  testWidgets('an entry that only admits Remove has no form by address', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..renewals = <Map<String, Object?>>[renewalRow('demo/app/gone', 5)];
    await openRenewals(tester, h);
    await tapText(tester, 'demo/app/gone');
    routerOf(tester).go('/renewals/edit');
    await tester.pumpAndSettle();

    expect(at(tester), '/renewals/entry');
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('without a connected account, registering says why it cannot', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..accounts = <Map<String, String>>[];
    await openRenewals(tester, h);

    final FilledButton button = tester.widget(
      find.ancestor(
        of: find.text('Register secret'),
        matching: find.bySubtype<FilledButton>(),
      ),
    );
    expect(button.onPressed, isNull);
    expect(
      find.text('No account is connected to the portal yet.'),
      findsOneWidget,
    );
    routerOf(tester).go('/renewals/register');
    await tester.pumpAndSettle();
    expect(at(tester), '/renewals');
  });

  testWidgets('no title is cut on a narrow phone with large text', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openRenewals(tester, Harness(), size: const Size(320, 640));
    await tapText(tester, 'Register secret');

    expect(
      tester
          .renderObject<RenderParagraph>(find.text('Register a secret'))
          .didExceedMaxLines,
      isFalse,
    );
    expect(
      tester.getBottomRight(find.text('Register a secret')).dx,
      lessThanOrEqualTo(320 - 40),
    );
  });

  testWidgets('leaving while the marks are read asks no other account', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..listGate = Completer<void>()
      ..renewals = <Map<String, Object?>>[
        renewalRow('demo/app/database', 1),
        renewalRow('demo/app/worker', 8, account: 'develop'),
      ];
    await openRenewals(tester, h);
    await tapText(tester, 'History');
    h.listGate!.complete();
    await tester.pumpAndSettle();

    expect(h.to('/api/secrets'), hasLength(1));
    expect(tester.takeException(), isNull);
  });
}
