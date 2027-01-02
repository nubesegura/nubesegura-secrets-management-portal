import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/api/history_browser.dart';

import 'support/fakes.dart';
import 'support/screens.dart';

Future<void> openHistory(
  WidgetTester tester,
  Harness h, {
  Size size = web,
}) async {
  await open(tester, h, size: size);
  await tapText(tester, 'History');
}

Map<String, String> asked(Harness h) =>
    h.to('/api/history').last.url.queryParameters;

void main() {
  testWidgets('records come as the server orders them, with their time zone', (
    WidgetTester tester,
  ) async {
    await openHistory(tester, Harness());

    expect(find.text('31 Dec 2026 15:04 UTC'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('31 Dec 2026 15:04 UTC')).dy,
      lessThan(tester.getTopLeft(find.text('29 Dec 2026 15:00 UTC')).dy),
    );
    for (final String word in <String>[
      'Changed',
      'Rejected',
      'Unknown',
      'Failed',
    ]) {
      expect(find.text(word), findsOneWidget);
    }
    // The end of the history: nothing offers more.
    expect(find.text('Load older records'), findsNothing);
  });

  testWidgets('every filter goes to the server and none to the address', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openHistory(tester, h);

    await tester.tap(find.byKey(const ValueKey<String>('Account')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Demo production - 210987654321');
    await tester.tap(find.byKey(const ValueKey<String>('Result')));
    await tester.pumpAndSettle();
    await tapText(tester, 'Rejected');
    await write(tester, 'secret filter', 'database');
    await write(tester, 'person filter', 'demo.user');
    await tester.pump(HistoryBrowser.typingPause);
    await tester.pumpAndSettle();

    expect(asked(h), <String, String>{
      'account': 'production',
      'result': 'rejected',
      'secret': 'database',
      'person': 'demo.user',
    });
    expect('${h.browser.location}', isNot(contains('database')));

    await tapText(tester, 'Dates');
    await tester.tap(find.text('1').last);
    await tester.tap(find.text('1').last);
    await tapText(tester, 'Save');
    expect(asked(h)['from'], matches(r'^\d{4}-\d{2}-01$'));
    expect(asked(h)['to'], asked(h)['from']);

    await tapText(tester, 'Clear');
    expect(asked(h), isEmpty);
    expect(find.text('database'), findsNothing);
  });

  testWidgets('a page without records but with more says how far it looked', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..pages = <Map<String, Object?>>[
        historyPage(<Map<String, Object?>>[], next: 'first'),
        historyPage(<Map<String, Object?>>[
          historyRow(1, 'changed'),
        ], next: 'second'),
        historyPage(<Map<String, Object?>>[]),
      ];
    await openHistory(tester, h);
    expect(find.textContaining('Searched back to 1 Dec 2026.'), findsOneWidget);
    expect(find.text('There are no changes yet'), findsNothing);

    await tapText(tester, 'Load older records');
    expect(asked(h), <String, String>{'cursor': 'first'});
    await tapText(tester, 'Load older records');

    // A last page with nothing keeps what was there.
    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('Load older records'), findsNothing);
  });

  testWidgets('an empty history and no matches are told apart', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..pages = <Map<String, Object?>>[historyPage(<Map<String, Object?>>[])];
    await openHistory(tester, h);
    expect(find.text('There are no changes yet'), findsOneWidget);

    await write(tester, 'person filter', 'nobody');
    await tester.pump(HistoryBrowser.typingPause);
    await tester.pumpAndSettle();
    expect(find.text('No records match. Clear the filters.'), findsOneWidget);
  });

  testWidgets('a history that is loading says so', (WidgetTester tester) async {
    final Harness h = Harness()..historyGate = Completer<void>();
    await open(tester, h, size: web);
    await tester.tap(find.text('History'));
    // The router takes one frame and the new page another.
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.text('There are no changes yet'), findsNothing);

    h.historyGate!.complete();
    await tester.pumpAndSettle();
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('a history that cannot be read is an error, never empty', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..historyStatus = 503;
    await openHistory(tester, h);
    expect(find.text('The history cannot be read now.'), findsOneWidget);
    expect(find.text('There are no changes yet'), findsNothing);

    h.historyStatus = 200;
    await tapText(tester, 'Try again');
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('a refused history does not ask for ever', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness(access: 'auditor')..historyStatus = 403;
    await open(tester, h);

    expect(find.textContaining('no access to this portal'), findsOneWidget);
    expect(h.to('/api/history'), hasLength(1));
    expect(h.to('/api/session'), hasLength(2));

    h.historyStatus = 200;
    await tapText(tester, 'Try again');
    expect(find.text('Changed'), findsOneWidget);
  });

  testWidgets('a record is a panel on the web, with plain text', (
    WidgetTester tester,
  ) async {
    const String reason = '[link](https://example.com) <b>demo</b>';
    final Harness h = Harness()
      ..pages = <Map<String, Object?>>[
        historyPage(<Map<String, Object?>>[
          // With a character that reorders what follows it.
          historyRow(1, null, reason: '\u202E$reason', notice: 'not_confirmed'),
        ]),
      ];
    await openHistory(tester, h);
    await tapText(tester, '31 Dec 2026 15:00 UTC');

    // A missing result is never a change.
    expect(find.text('Unknown'), findsNWidgets(2));
    expect(find.text('Changed'), findsNothing);
    expect(find.text(reason), findsOneWidget);
    expect(find.text('One key: password'), findsOneWidget);
    expect(find.text('The email notice is not confirmed'), findsOneWidget);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect('${h.browser.location}', isNot(contains('00000000')));

    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.text(reason), findsNothing);
  });

  testWidgets('a record is a page of its own on a phone', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness(access: 'auditor');
    await open(tester, h);
    await tester.tap(find.byType(ListTile).at(1));
    await tester.pumpAndSettle();

    expect(find.text('Record'), findsOneWidget);
    expect(
      find.text('The secret changed after the person opened it.'),
      findsOneWidget,
    );
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Rejected'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    expect(h.to('/api/history'), hasLength(1));
  });

  testWidgets('the filters of a phone open on a sheet', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openHistory(tester, h, size: phone);
    await tapText(tester, 'Filters');
    await write(tester, 'person filter', 'demo');
    await tapText(tester, 'Done');
    await tester.pump(HistoryBrowser.typingPause);
    await tester.pumpAndSettle();

    expect(find.text('Filters (1)'), findsOneWidget);
    expect(asked(h), <String, String>{'person': 'demo'});
  });

  testWidgets(
    'the type goes with the other filters, and renewals has no result',
    (WidgetTester tester) async {
      final Harness h = Harness();
      await openHistory(tester, h);
      await tester.tap(find.byKey(const ValueKey<String>('Result')));
      await tester.pumpAndSettle();
      await tapText(tester, 'Rejected');

      Future<void> choose(String type) async {
        await tester.tap(find.byKey(const ValueKey<String>('Type')));
        await tester.pumpAndSettle();
        await tapText(tester, type);
      }

      await choose('Secret changes');
      expect(asked(h), <String, String>{
        'result': 'rejected',
        'type': 'changes',
      });
      await choose('Renewals');
      expect(asked(h), <String, String>{'type': 'renewals'});
      expect(
        tester
            .widget<DropdownButton<Object?>>(
              find.descendant(
                of: find.byKey(const ValueKey<String>('Result')),
                matching: find.byWidgetPredicate(
                  (Widget w) => w is DropdownButton,
                ),
              ),
            )
            .onChanged,
        isNull,
      );
      await choose('All');
      expect(asked(h), isEmpty);
    },
  );

  testWidgets('an edit shows its action and the dates before and after', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..pages = <Map<String, Object?>>[
        historyPage(<Map<String, Object?>>[
          editRow(2, 'edit'),
          editRow(
            1,
            'register',
            reason: null,
            periodBefore: null,
            dateBefore: null,
          ),
          historyRow(1, 'changed'),
        ]),
      ];
    await openHistory(tester, h);

    expect(find.text('Renewal edited'), findsOneWidget);
    expect(find.text('Renewal registered'), findsOneWidget);
    expect(find.text('14 Jan 2027 to 3 Mar 2027'), findsOneWidget);
    expect(find.text('Changed'), findsOneWidget);
    expect(find.text('Unknown'), findsNothing);

    await tapText(tester, 'Renewal registered');
    expect(find.text('3 Mar 2027'), findsWidgets);
    expect(find.text('Every 60 days'), findsOneWidget);
    expect(find.text('Reason'), findsNothing);
    expect(find.text('Not read'), findsNothing);
    expect(find.textContaining('email'), findsNothing);
  });

  testWidgets('an action that the page does not know is plain text', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..pages = <Map<String, Object?>>[
        historyPage(<Map<String, Object?>>[
          editRow(1, 'archive'),
          historyRow(1, 'changed'),
        ]),
      ];
    await openHistory(tester, h);

    expect(find.text('archive'), findsOneWidget);
    expect(find.text('Changed'), findsOneWidget);
  });
}
