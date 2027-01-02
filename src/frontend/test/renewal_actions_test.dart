import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';
import 'support/renewal_screens.dart';
import 'support/screens.dart';

const String reason = 'The vendor moved the date';

String at(WidgetTester tester) =>
    GoRouter.of(tester.element(find.byType(Scaffold).last)).state.uri
        .toString();

String dateField(WidgetTester tester) => tester
    .widget<TextField>(
      find.descendant(
        of: find.byKey(const ValueKey<String>('next date')),
        matching: find.byType(TextField),
      ),
    )
    .controller!
    .text;

Future<void> openEdit(WidgetTester tester, Harness h) async {
  await openRenewals(tester, h);
  await tapText(tester, 'demo/app/database');
  await tapText(tester, 'Edit');
}

Future<void> chooseSecret(WidgetTester tester, String name) async {
  await tester.tap(find.byKey(const ValueKey<String>('secret')));
  await tester.pumpAndSettle();
  await tapText(tester, name);
}

Future<void> openRegister(WidgetTester tester, Harness h) async {
  await openRenewals(tester, h);
  await tapText(tester, 'Register secret');
}

Future<void> remove(WidgetTester tester) async {
  await tapText(tester, 'demo/app/database');
  await tapText(tester, 'Remove');
  await write(tester, 'reason', reason);
  await tester.tap(find.widgetWithText(FilledButton, 'Remove').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('register: dates from the day of the server, no typed name', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRegister(tester, h);

    expect(at(tester), '/renewals/register');
    await chooseAccount(tester);
    // The day of the server plus 90, not of the clock of the computer.
    expect(dateField(tester), '2 Apr 2027');
    await tapText(tester, '30');
    expect(dateField(tester), '1 Feb 2027');

    await tester.tap(find.byKey(const ValueKey<String>('secret')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Already registered'), findsWidgets);
    expect(find.textContaining('Rotates automatically'), findsWidgets);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();
    // The only field that takes text is the date.
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('register saves what was chosen', (WidgetTester tester) async {
    final Harness h = Harness()..renewals = <Map<String, Object?>>[];
    await openRegister(tester, h);
    await tapText(tester, 'Save');
    expect(find.text('Choose an account'), findsWidgets);
    expect(h.edits, isEmpty);

    await chooseAccount(tester);
    await tapText(tester, 'Save');
    expect(find.text('Choose a secret.'), findsOneWidget);
    await chooseSecret(tester, 'demo/app/api');
    await tapText(tester, 'Save');

    expect(h.edits.single, <String, Object?>{
      'edit_id': h.edits.single['edit_id'],
      'action': 'register',
      'account': 'production',
      'secret': 'demo/app/api-AbCdEf',
      'period_days': 90,
      'next_date': '2027-04-02',
    });
    expect(at(tester), '/renewals');
    expect(find.text('Renewal saved'), findsOneWidget);
  });

  testWidgets('a date out of range is said next to its field', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'reason', reason);

    for (final String wrong in <String>[dayFromToday(-1), dayFromToday(731)]) {
      await write(tester, 'next date', wrong);
      await tapText(tester, 'Save');
      expect(
        find.text('Choose a day from today to 730 days ahead.'),
        findsOneWidget,
        reason: wrong,
      );
    }
    expect(h.edits, isEmpty);
    for (final String right in <String>[dayFromToday(0), dayFromToday(730)]) {
      await write(tester, 'next date', right);
      await tapText(tester, 'Save');
      expect(h.edits.last['next_date'], right);
      await tapText(tester, 'Edit');
      await write(tester, 'reason', reason);
    }
  });

  testWidgets('register: an account that is not available, or with none left', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRegister(tester, h);
    h.listStatus = 503;
    await chooseAccount(tester);
    expect(find.text('This account is not available now.'), findsOneWidget);

    h.listStatus = 200;
    h.secretsOf['develop'] = <Map<String, Object?>>[];
    await chooseAccount(tester, 'Demo development - 123456789012');
    expect(
      find.text('No secret is left to register in this account.'),
      findsOneWidget,
    );
  });

  testWidgets('edit proposes the start day plus the new period', (
    WidgetTester tester,
  ) async {
    // Started 93 days ago: 30 days from there has passed, 180 has not.
    final Harness h = Harness();
    await openEdit(tester, h);

    expect(at(tester), '/renewals/edit');
    expect(
      find.text('Visible in the history. Do not write a value here.'),
      findsOneWidget,
    );
    expect(dateField(tester), '30 Dec 2026');
    await tapText(tester, '180');
    expect(dateField(tester), '30 Mar 2027');
    await tapText(tester, '30');
    expect(dateField(tester), '2 Jan 2027');
    await tapText(tester, 'Save');
    expect(
      find.text('Write a reason of 10 to 500 characters.'),
      findsOneWidget,
    );
    expect(h.edits, isEmpty);

    await write(tester, 'reason', reason);
    await tapText(tester, 'Save');
    expect(h.edits.single, <String, Object?>{
      'edit_id': h.edits.single['edit_id'],
      'action': 'edit',
      'account': 'production',
      'secret': 'demo/app/database-AbCdEf',
      'version': '00000000-0000-4000-8000-000000000001',
      'period_days': 30,
      'next_date': '2027-01-02',
      'reason': reason,
    });
    expect(at(tester), '/renewals/entry');
    expect(find.text('Renewal saved'), findsOneWidget);
  });

  testWidgets('a refusal keeps what was written and gives its cause', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    h.editAnswers.add((_) => Harness.error(503, 'not_recorded')(''));
    await openEdit(tester, h);
    await write(tester, 'next date', dayFromToday(5));
    await write(tester, 'reason', reason);
    await tapText(tester, 'Save');

    expect(
      find.text('Nothing was saved. The edit could not be recorded.'),
      findsOneWidget,
    );
    expect(find.text(reason), findsOneWidget);
    expect(at(tester), '/renewals/edit');
  });

  testWidgets('changed meanwhile shows the entry as it is now', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'next date', dayFromToday(5));
    await write(tester, 'reason', reason);
    h.editAnswers.add((_) {
      h.renewals = <Map<String, Object?>>[renewalRow('demo/app/database', 60)];
      return Harness.error(409, 'changed_meanwhile')('');
    });
    await tapText(tester, 'Save');

    expect(at(tester), '/renewals/entry');
    expect(
      find.text(
        'This entry changed after you opened it. Nothing was saved. Check it '
        'and try again.',
      ),
      findsOneWidget,
    );
    expect(find.text('60 days left'), findsWidgets);
  });

  testWidgets('not confirmed reads the register again', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'next date', dayFromToday(5));
    await write(tester, 'reason', reason);
    h.editAnswers
      ..add((_) async => http.Response('', 504))
      ..add((_) => Harness.error(409, 'changed_meanwhile')(''));
    final int reads = h.to('/api/renewals').length;
    await tapText(tester, 'Save');
    await waitRetry(tester);

    expect(
      find.text(
        'It could not be confirmed. Check the entry before you try again.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Nothing was saved'), findsNothing);
    // Two tries and one reading.
    expect(h.to('/api/renewals').length, reads + 3);
  });

  testWidgets('remove asks first, with its reason', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRenewals(tester, h);
    await tapText(tester, 'demo/app/database');
    await tapText(tester, 'Remove');
    expect(
      find.text(
        'Remove this entry? The reminders stop. The secret is not changed.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(FilledButton, 'Remove').last);
    await tester.pumpAndSettle();
    expect(
      find.text('Write a reason of 10 to 500 characters.'),
      findsOneWidget,
    );
    await tapText(tester, 'Cancel');
    expect(h.edits, isEmpty);

    h.editAnswers.add((Map<String, Object?> edit) {
      h.renewals = <Map<String, Object?>>[];
      return h.saved(edit);
    });
    await tapText(tester, 'Remove');
    await write(tester, 'reason', reason);
    await tester.tap(find.widgetWithText(FilledButton, 'Remove').last);
    await tester.pumpAndSettle();

    expect(h.edits.single['action'], 'remove');
    expect(at(tester), '/renewals');
    expect(find.text('Entry removed'), findsOneWidget);
    expect(find.text('No secret is registered yet.'), findsOneWidget);
  });

  testWidgets('a removal of an entry that is gone says it', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openRenewals(tester, h);
    h.editAnswers.add((_) {
      h.renewals = <Map<String, Object?>>[];
      return Harness.error(409, 'changed_meanwhile')('');
    });
    await remove(tester);

    expect(at(tester), '/renewals');
    expect(find.textContaining('This entry changed'), findsOneWidget);
  });

  testWidgets('leaving a form with something written asks first', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'reason', reason);
    expect(h.guarded, isTrue);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(find.text('Leave without saving?'), findsOneWidget);
    await tapText(tester, 'Stay');
    expect(at(tester), '/renewals/edit');
    await tapText(tester, 'Cancel');
    await tapText(tester, 'Leave');
    expect(at(tester), '/renewals/entry');
    expect(h.guarded, isFalse);
  });

  testWidgets('a session that ends while sending says it may be saved', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'next date', dayFromToday(5));
    await write(tester, 'reason', reason);
    h.editAnswers.add((_) {
      h.browser.elsewhere!();
      return Future<http.Response>.value(http.Response('{}', 200));
    });
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('The last edit may or may not have been saved.'),
      findsOneWidget,
    );
  });

  testWidgets('the forms fit a narrow phone with large text', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final Harness h = Harness();
    h.secretsOf['production'] = <Map<String, Object?>>[
      ...h.secrets,
      secretRow('demo/app/new', 'Demo new', null),
    ];
    await openRenewals(tester, h, size: const Size(320, 640));
    await tapText(tester, 'Register secret');
    await chooseAccount(tester);
    await chooseSecret(tester, 'demo/app/new');
    await tapText(tester, 'Cancel');
    await tapText(tester, 'Leave');
    await scrollToText(tester, 'demo/app/database');
    await tapText(tester, 'demo/app/database');
    await scrollToText(tester, 'Edit');
    await tapText(tester, 'Edit');
    await tapText(tester, 'Cancel');
    await scrollToText(tester, 'Remove');
    await tapText(tester, 'Remove');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the same edit tried again is the same request', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);

    Future<void> saveFiveDays() async {
      await write(tester, 'next date', dayFromToday(5));
      await write(tester, 'reason', reason);
      await tapText(tester, 'Save');
    }

    h.editAnswers.add((_) => Harness.error(503, 'not_confirmed')(''));
    await saveFiveDays();
    await tapText(tester, 'Edit');
    await saveFiveDays();

    expect(h.edits, hasLength(2));
    expect(h.edits.last, h.edits.first);
  });

  testWidgets('a saved edit of an entry that is gone shows the register', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await openEdit(tester, h);
    await write(tester, 'next date', dayFromToday(5));
    await write(tester, 'reason', reason);
    h.editAnswers.add((Map<String, Object?> edit) async {
      // Another person removed it later: a repeated request has no entry.
      h.renewals = <Map<String, Object?>>[];
      return http.Response(
        '{"edit_id":"${edit['edit_id']}","entry":null}',
        200,
      );
    });
    await tapText(tester, 'Save');

    expect(at(tester), '/renewals');
    expect(find.text('No secret is registered yet.'), findsOneWidget);
    expect(find.text('Renewal saved'), findsNothing);
  });
}
