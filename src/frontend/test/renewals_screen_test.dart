import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';
import 'support/renewal_screens.dart';
import 'support/screens.dart';

/// The register of every state of the limits of the filters.
Harness limits() => Harness()
  ..renewals = <Map<String, Object?>>[
    for (final int days in <int>[-1, 0, 15, 16, 30, 31])
      renewalRow('demo/app/days$days', days),
  ];

Finder row(int days) => find.text('demo/app/days$days');

String at(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).last)).state.uri
        .toString();

void main() {
  testWidgets('the menu has Renewals for both groups', (
    WidgetTester tester,
  ) async {
    await open(tester, Harness(access: 'auditor'), size: phone);

    // The first screen of an Auditor does not change.
    expect(at(tester), '/history');
    final NavigationBar menu = tester.widget(find.byType(NavigationBar));
    expect(menu.destinations, hasLength(2));
    await tapText(tester, 'Renewals');
    expect(at(tester), '/renewals');
  });

  testWidgets('an Auditor reads, is told why, and asks for no secret', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness(access: 'auditor');
    await openRenewals(tester, h);

    expect(find.text('demo/app/database'), findsOneWidget);
    expect(find.text('Register secret'), findsNothing);
    expect(
      find.text(
        'The state of the secrets in their accounts is not checked in this '
        'view.',
      ),
      findsOneWidget,
    );
    expect(h.to('/api/secrets'), isEmpty);
    await tapText(tester, 'demo/app/database');
    expect(find.text('Edit'), findsNothing);
    expect(find.text('Remove'), findsNothing);

    final GoRouter router = GoRouter.of(
      tester.element(find.byType(NavigationRail)),
    );
    for (final String path in <String>[
      '/renewals/register',
      '/renewals/edit',
    ]) {
      router.go(path);
      await tester.pumpAndSettle();
      expect(at(tester), '/history', reason: path);
    }
  });

  testWidgets('after the login only /renewals is kept', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await h.signedIn('/renewals/edit?secret=demo');
    await tester.pumpWidget(h.app());
    await tester.pumpAndSettle();

    expect(at(tester), '/renewals');
    expect('${h.browser.location}', isNot(contains('demo')));
  });

  testWidgets('each filter keeps the overdue entry first', (
    WidgetTester tester,
  ) async {
    await openRenewals(tester, limits());

    expect(find.text('Overdue by 1 day'), findsOneWidget);
    expect(find.byIcon(Icons.error), findsOneWidget);
    expect(find.text('Due today'), findsOneWidget);
    expect(find.text('31 days left'), findsOneWidget);
    for (final (String filter, List<int> shown) in <(String, List<int>)>[
      ('15 days or less (3)', <int>[-1, 0, 15]),
      ('1 month or less (5)', <int>[-1, 0, 15, 16, 30]),
      ('All (6)', <int>[-1, 0, 15, 16, 30, 31]),
    ]) {
      await tapText(tester, filter);
      for (final int days in <int>[-1, 0, 15, 16, 30, 31]) {
        expect(
          row(days),
          shown.contains(days) ? findsOneWidget : findsNothing,
          reason: '$filter: $days',
        );
      }
      expect(
        tester.getTopLeft(row(-1)).dy,
        lessThan(tester.getTopLeft(row(0)).dy),
      );
      expect(find.text('${shown.length} entries shown'), findsOneWidget);
    }
    // No address names the filter.
    expect(at(tester), '/renewals');
  });

  testWidgets('empty and no matches are told apart', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..renewals = <Map<String, Object?>>[];
    await openRenewals(tester, h);
    expect(find.text('No secret is registered yet.'), findsOneWidget);
    expect(find.text('Register secret'), findsOneWidget);

    await tapText(tester, 'History');
    h.renewals = <Map<String, Object?>>[renewalRow('demo/app/api', 200)];
    await tapText(tester, 'Renewals');
    await tapText(tester, '15 days or less (0)');
    expect(find.text('Nothing is due in this time.'), findsOneWidget);
    expect(find.text('No secret is registered yet.'), findsNothing);
  });

  testWidgets('a register that cannot be read is an error, never empty', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..renewalsStatus = 503;
    await openRenewals(tester, h);
    expect(find.text('The register is not available now.'), findsOneWidget);
    expect(find.text('No secret is registered yet.'), findsNothing);

    h.renewalsStatus = 200;
    h.renewalsComplete = false;
    await tapText(tester, 'Try again');
    expect(find.text('Not all the entries are shown.'), findsOneWidget);
    expect(find.text('demo/app/database'), findsOneWidget);
  });

  testWidgets(
    'the dates show first and the marks arrive one account at a time',
    (WidgetTester tester) async {
      final Harness h = Harness()
        ..listGate = Completer<void>()
        ..renewals = <Map<String, Object?>>[
          renewalRow('demo/app/database', -3),
          renewalRow('demo/rds/main', 2),
          renewalRow('demo/app/gone', 5),
          renewalRow('demo/app/worker', 8, account: 'develop'),
          renewalRow('demo/app/old', 20, account: 'legacy'),
        ];
      h.listStatusOf['develop'] = 503;
      await openRenewals(tester, h);

      expect(find.text('demo/app/database'), findsOneWidget);
      expect(find.text('Account not connected'), findsOneWidget);
      // The name alone: the portal no longer knows the ID.
      expect(find.text('Demo legacy'), findsOneWidget);
      expect(find.text('Not in the portal any more'), findsNothing);
      expect(h.to('/api/secrets'), hasLength(1));

      h.listGate!.complete();
      await tester.pumpAndSettle();

      expect(
        h.to('/api/secrets').map((r) => r.url.queryParameters['account']),
        <String>['develop', 'production'],
      );
      expect(find.text('Not in the portal any more'), findsOneWidget);
      expect(find.text('Rotates automatically'), findsOneWidget);
      expect(find.text('Could not be checked'), findsOneWidget);
      expect(find.text('Demo production - 210987654321'), findsNWidgets(3));
    },
  );

  testWidgets('what was not checked is never told as gone', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..complete = false
      ..renewals = <Map<String, Object?>>[renewalRow('demo/app/gone', 5)];
    await openRenewals(tester, h);
    expect(find.text('Could not be checked'), findsOneWidget);

    for (final int status in <int>[429, 500, 503]) {
      await tapText(tester, 'History');
      h.listStatus = status;
      await tapText(tester, 'Renewals');
      expect(find.text('Could not be checked'), findsOneWidget);
      expect(find.text('Not in the portal any more'), findsNothing);
    }
  });

  testWidgets('a mark leaves only Remove', (WidgetTester tester) async {
    final Harness h = Harness()
      ..renewals = <Map<String, Object?>>[renewalRow('demo/app/gone', 5)];
    await openRenewals(tester, h);
    await tapText(tester, 'demo/app/gone');

    expect(find.widgetWithText(FilledButton, 'Remove'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
  });

  testWidgets('the entry has its address, and closing returns to the row', (
    WidgetTester tester,
  ) async {
    await openRenewals(tester, Harness());
    await tapText(tester, 'demo/app/database');

    expect(at(tester), '/renewals/entry');
    expect(find.text('Edited by demo.user'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Edit'), findsOneWidget);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();

    expect(at(tester), '/renewals');
    final BuildContext focused = FocusManager.instance.primaryFocus!.context!;
    expect(
      find.descendant(
        of: find.byElementPredicate((Element e) => e == focused),
        matching: find.text('demo/app/database'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('on a phone the entry is a page with a back button', (
    WidgetTester tester,
  ) async {
    await openRenewals(tester, Harness(), size: phone);
    await tapText(tester, 'demo/app/database');

    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Entry'), findsOneWidget);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(at(tester), '/renewals');
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('a narrow phone with large text cuts nothing', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openRenewals(
      tester,
      Harness()
        ..mode = 'practice'
        ..renewals = <Map<String, Object?>>[
          renewalRow('demo/application/with/a/very/long/name/database', -30),
          renewalRow('demo/app/old', 20, account: 'legacy'),
        ],
      size: const Size(320, 640),
    );
    expect(tester.takeException(), isNull);
    await scrollToText(tester, 'demo/app/old');
    await tapText(tester, 'demo/app/old');
    expect(tester.takeException(), isNull);
  });
}
