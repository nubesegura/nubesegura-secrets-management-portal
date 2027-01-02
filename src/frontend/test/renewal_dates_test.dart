import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'renewal_actions_test.dart' show at;
import 'support/fakes.dart';
import 'support/renewal_screens.dart';
import 'support/screens.dart';

const String reason = 'Changed on the site of the vendor';
const String notChecked =
    'The secret changed. If it is in Renewals, check its date. Only if the '
    'date did not move, use Already renewed with the day of this change.';

Future<void> openEntry(
  WidgetTester tester,
  Harness h, {
  Size size = web,
}) async {
  await openRenewals(tester, h, size: size);
  await tapText(tester, 'demo/app/database');
}

Future<void> changeFromEntry(WidgetTester tester) async {
  await tapText(tester, 'Change secret');
  await writeChange(tester);
  await tapText(tester, 'Review change');
  await tapText(tester, 'Change secret');
}

Future<void> openRenew(WidgetTester tester, Harness h) async {
  await openEntry(tester, h);
  await tapText(tester, 'Already renewed');
}

String renewedOn(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('renewed on')),
        matching: find.byType(TextField),
      ),
    )
    .controller!
    .text;

Future<void> goTo(WidgetTester tester, String path) async {
  GoRouter.of(tester.element(find.byType(Scaffold).last)).go(path);
  await tester.pumpAndSettle();
}

Map<String, String> renewal(String status, [int? days]) => <String, String>{
  'status': status,
  if (days != null) 'next_date': dayFromToday(days),
};

void main() {
  testWidgets('"Change secret" is the main action, and goes and comes back', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEntry(tester, h);
    expect(find.widgetWithText(FilledButton, 'Change secret'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Edit'), findsNothing);

    await tapText(tester, 'Change secret');
    expect(at(tester), '/renewals/change');
    expect(find.byKey(const ValueKey<String>('value')), findsOneWidget);
    expect(find.text('Demo production - Production'), findsNothing);
    expect(
      find.text('Demo production - 210987654321 - Production'),
      findsOneWidget,
    );
    expect(
      h.to('/api/secret').last.url.queryParameters['secret'],
      'demo/app/database-AbCdEf',
    );

    await tapText(tester, 'Cancel');
    expect(at(tester), '/renewals/entry');
    expect(find.text('Already renewed'), findsOneWidget);
  });

  testWidgets('after a change the register shows the new date', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    h.answers.add(Harness.result('changed', renewal: renewal('updated', 90)));
    await openEntry(tester, h);
    await tapText(tester, 'Change secret');
    await writeChange(tester);
    await tapText(tester, 'Review change');
    h.renewals = <Map<String, Object?>>[renewalRow('demo/app/database', 90)];
    await tapText(tester, 'Change secret');

    expect(find.text('Secret changed'), findsOneWidget);
    expect(find.text('Next renewal: 2 Apr 2027'), findsOneWidget);
    await tapText(tester, 'Back to the renewal');

    expect(at(tester), '/renewals/entry');
    expect(find.text('Next date: 2 Apr 2027'), findsOneWidget);
    expect(find.text('90 days left'), findsWidgets);
  });

  testWidgets('leaving a written form from an entry asks first', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEntry(tester, h);
    await tapText(tester, 'Change secret');
    await write(tester, 'reason', reason);
    await tapText(tester, 'Cancel');
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(h.guarded, isTrue);
  });

  final Map<String, (Object?, String?)> lines = <String, (Object?, String?)>{
    'updated': (renewal('updated', 90), 'Next renewal: 2 Apr 2027'),
    'kept': (
      renewal('kept', 90),
      'Next renewal: 2 Apr 2027. A newer renewal is already registered, '
          'so the date did not move.',
    ),
    'not updated': (
      <String, Object?>{'status': 'not_updated', 'next_date': null},
      'The secret changed, but its renewal date may not have been updated. '
          'Check its entry in Renewals. Only if the date did not move, use '
          'Already renewed with the day of this change.',
    ),
    'not checked': (renewal('not_checked'), notChecked),
    'a status this page does not know': (renewal('later'), notChecked),
    'an updated date that cannot be read': (
      <String, Object?>{'status': 'updated', 'next_date': 7},
      notChecked,
    ),
    'not registered': (null, null),
  };
  for (final MapEntry<String, (Object?, String?)> c in lines.entries) {
    testWidgets('result of a change: ${c.key}', (WidgetTester tester) async {
      final Harness h = Harness();
      h.answers.add(Harness.result('changed', renewal: c.value.$1));
      await open(tester, h);
      await openSecret(tester);
      await writeChange(tester);
      await tapText(tester, 'Review change');
      await tapText(tester, 'Change secret');

      expect(find.text('Secret changed'), findsOneWidget);
      expect(find.text('Back to secrets'), findsOneWidget);
      if (c.value.$2 case final String line) {
        expect(find.text(line), findsOneWidget);
      } else {
        expect(find.textContaining('renewal'), findsNothing);
      }
    });
  }

  testWidgets('an unknown result points to "Already renewed"', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    h.answers.add(Harness.result('unknown'));
    await openEntry(tester, h);
    await changeFromEntry(tester);

    expect(
      find.text(
        'If it is in Renewals and it did change, use Already renewed with the '
        'day of that change.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Next renewal'), findsNothing);
  });

  testWidgets('a secret that only admits "Remove" offers neither action', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..renewals = <Map<String, Object?>>[
        renewalRow('demo/app/database', 3, account: 'legacy'),
      ];
    await openEntry(tester, h);

    expect(find.text('Remove'), findsOneWidget);
    expect(find.text('Change secret'), findsNothing);
    expect(find.text('Already renewed'), findsNothing);
  });

  testWidgets('an auditor has neither action, not even by the address', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..access = 'auditor';
    await openEntry(tester, h);

    expect(find.text('Change secret'), findsNothing);
    expect(find.text('Already renewed'), findsNothing);
    await goTo(tester, '/renewals/change');
    expect(at(tester), '/history');
  });

  testWidgets('the address of the form opens only the secret of the entry', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h, size: web);
    await openSecret(tester);
    await tapText(tester, 'Cancel');
    await tapText(tester, 'Renewals');
    // No entry open, then another one.
    await goTo(tester, '/renewals/change');
    expect(at(tester), '/renewals');
    await tapText(tester, 'demo/app/api');
    await goTo(tester, '/renewals/change');
    expect(at(tester), isNot('/renewals/change'));
    expect(find.byKey(const ValueKey<String>('value')), findsNothing);
  });

  testWidgets('the help of "Renewed on" is whole with large text', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await openEntry(tester, Harness(), size: const Size(320, 640));
    await scrollToText(tester, 'Already renewed');
    await tapText(tester, 'Already renewed');

    final RenderParagraph help = tester.renderObject<RenderParagraph>(
      find.textContaining('which may not be today'),
    );
    expect(help.didExceedMaxLines, isFalse);
  });

  testWidgets('"Already renewed": today, the resulting date and what is sent', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRenew(tester, h);
    expect(renewedOn(tester), '2 Jan 2027');
    // The day of the change, which is not always the day of the form.
    expect(find.textContaining('which may not be today'), findsOneWidget);
    expect(find.text('Next date: 2 Apr 2027'), findsOneWidget);

    await tapText(tester, 'Save');
    expect(h.edits, isEmpty);
    expect(
      find.text('Write a reason of 10 to 500 characters.'),
      findsOneWidget,
    );

    await write(tester, 'renewed on', dayFromToday(-2));
    expect(find.text('Next date: 31 Mar 2027'), findsOneWidget);
    await write(tester, 'reason', reason);
    await tapText(tester, 'Save');

    expect(h.edits.single, <String, Object?>{
      'edit_id': h.edits.single['edit_id'],
      'action': 'renew',
      'account': 'production',
      'secret': 'demo/app/database-AbCdEf',
      'version': '00000000-0000-4000-8000-000000000001',
      'renewed_on': dayFromToday(-2),
      'reason': reason,
    });
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Renewal saved'), findsOneWidget);
  });

  testWidgets('"Already renewed" only from the start day to today', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRenew(tester, h);
    await write(tester, 'reason', reason);
    // The start day of the entry is 93 days before today.
    for (final String wrong in <String>[dayFromToday(1), dayFromToday(-94)]) {
      await write(tester, 'renewed on', wrong);
      await tapText(tester, 'Save');
      expect(
        find.text('Choose a day from 1 Oct 2026 to today.'),
        findsOneWidget,
        reason: wrong,
      );
      expect(find.textContaining('Next date: '), findsOneWidget);
    }
    expect(h.edits, isEmpty);
    await write(tester, 'renewed on', dayFromToday(-93));
    await tapText(tester, 'Save');
    expect(h.edits.single['renewed_on'], dayFromToday(-93));
  });

  testWidgets('a renewal without confirmation repeats with the same id', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    for (int i = 0; i < 2; i++) {
      h.editAnswers.add((_) async => http.Response('', 504));
    }
    await openRenew(tester, h);
    await write(tester, 'reason', reason);
    await tapText(tester, 'Save');
    await waitRetry(tester);
    expect(
      find.text(
        'It could not be confirmed. Check the entry before you try again.',
      ),
      findsOneWidget,
    );

    await tapText(tester, 'Already renewed');
    await write(tester, 'reason', reason);
    await tapText(tester, 'Save');
    expect(h.edits, hasLength(3));
    expect(
      h.edits.map((Map<String, Object?> e) => e['edit_id']).toSet(),
      hasLength(1),
    );
  });

  testWidgets('a refused renewal stays in the question', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    h.editAnswers.add((_) => Harness.error(400, 'date_invalid')(''));
    await openRenew(tester, h);
    await write(tester, 'reason', reason);
    await tapText(tester, 'Save');

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(
      find.text('Nothing was saved. Choose a day from 1 Oct 2026 to today.'),
      findsOneWidget,
    );
    h.editAnswers.add((_) => Harness.error(409, 'changed_meanwhile')(''));
    await tapText(tester, 'Save');
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.textContaining('This entry changed'), findsOneWidget);
  });

  testWidgets('the history: the new date of a change and a renewal', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..pages = <Map<String, Object?>>[
        historyPage(<Map<String, Object?>>[
          editRow(2, 'renew'),
          <String, Object?>{
            ...historyRow(1, 'changed', day: 30),
            'next_date': '2027-03-30',
          },
        ]),
      ];
    await open(tester, h, size: web);
    await tapText(tester, 'History');
    expect(find.text('Marked as renewed'), findsOneWidget);

    await tapText(tester, 'demo/app/database');
    expect(find.text('Next renewal'), findsOneWidget);
    expect(find.text('30 Mar 2027'), findsOneWidget);
  });

  testWidgets('narrow phone with large text: the entry and the question', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final Harness h = Harness();
    h.answers.add(Harness.result('changed', renewal: renewal('not_updated')));
    await openEntry(tester, h, size: const Size(320, 640));

    await scrollToText(tester, 'Already renewed');
    await tapText(tester, 'Already renewed');
    await tapText(tester, 'Save');
    await tapText(tester, 'Cancel');
    await changeFromEntry(tester);
    await tester.ensureVisible(find.text('Back to the renewal'));
    expect(tester.takeException(), isNull);
  });
}
