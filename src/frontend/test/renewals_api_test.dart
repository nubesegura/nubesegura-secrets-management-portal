import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:secrets_portal/api/api_client.dart';
import 'package:secrets_portal/api/models.dart';
import 'package:secrets_portal/api/renewal_models.dart';

import 'support/fakes.dart';

RenewalEdit removal() => const RenewalEdit(
  editId: '00000000-0000-4000-8000-0000000000aa',
  action: EditAction.remove,
  account: 'production',
  secret: 'demo/app/database-AbCdEf',
  version: '00000000-0000-4000-8000-000000000001',
  reason: 'It is not needed any more',
);

Future<http.Response> lost(Map<String, Object?> _) async =>
    http.Response('', 504);

/// Sends and lets the wait before the repetition pass.
Future<EditOutcome> send(WidgetTester tester, Harness h) async {
  final Future<EditOutcome> sent = h.api.editRenewal(removal());
  await tester.pump(ApiClient.retryWait);
  await tester.pump(ApiClient.retryWait);
  return sent;
}

void main() {
  test('the register is read with the days of the server', () {
    final RenewalList list = RenewalList.fromJson(<String, Object?>{
      'today': '2027-01-02',
      'complete': false,
      'entries': <Object?>[renewalRow('demo/app/api', 12)],
    });

    expect(list.today, DateTime.utc(2027, 1, 2));
    expect(list.complete, isFalse);
    expect(list.entries.single.nextDate, DateTime.utc(2027, 1, 14));
    expect(list.entries.single.daysLeft, 12);
    expect(list.entries.single.environment, Environment.production);
  });

  test('an entry that cannot be read is no list', () {
    for (final String field in <String>['days_left', 'version', 'next_date']) {
      final Map<String, Object?> row = renewalRow('demo/app/api', 12)
        ..remove(field);
      expect(
        () => RenewalList.fromJson(<String, Object?>{
          'today': '2027-01-02',
          'complete': true,
          'entries': <Object?>[row],
        }),
        throwsFormatException,
      );
    }
  });

  test('overdue entries stay first in every filter, by days of the server', () {
    final RenewalList list = RenewalList.fromJson(<String, Object?>{
      'today': '2027-01-02',
      'complete': true,
      'entries': <Object?>[
        // Not in order, to show that the overdue ones are put first anyway.
        for (final int days in <int>[0, 15, 16, 30, 31, -1])
          renewalRow('demo/app/days$days', days),
      ],
    });
    List<int> days(DueFilter filter) => <int>[
      for (final RenewalEntry e in dueEntries(list.entries, filter)) e.daysLeft,
    ];

    expect(days(DueFilter.all), <int>[-1, 0, 15, 16, 30, 31]);
    expect(days(DueFilter.fortnight), <int>[-1, 0, 15]);
    expect(days(DueFilter.month), <int>[-1, 0, 15, 16, 30]);
  });

  test('a proposed date is never before the day of the server', () {
    final DateTime today = DateTime.utc(2027, 1, 2);

    expect(proposedDate(today, 90, today: today), DateTime.utc(2027, 4, 2));
    expect(proposedDate(DateTime.utc(2026, 1, 1), 30, today: today), today);
    expect(isDateAllowed(today, today), isTrue);
    expect(isDateAllowed(today.add(const Duration(days: 730)), today), isTrue);
    expect(isDateAllowed(today.add(const Duration(days: 731)), today), isFalse);
    expect(
      isDateAllowed(today.subtract(const Duration(days: 1)), today),
      isFalse,
    );
  });

  test('a day is typed in either form, and only a real day', () {
    expect(parseTypedDay('2027-04-02'), DateTime.utc(2027, 4, 2));
    expect(parseTypedDay('2 Apr 2027'), DateTime.utc(2027, 4, 2));
    for (final String wrong in <String>['', '2027-02-30', '31 Apr 2027', 'x']) {
      expect(parseTypedDay(wrong), isNull, reason: wrong);
    }
  });

  testWidgets('each action sends only its fields', (WidgetTester tester) async {
    final Harness h = Harness();
    await h.signedIn();

    await h.api.editRenewal(removal());
    await h.api.editRenewal(
      RenewalEdit(
        editId: '00000000-0000-4000-8000-0000000000bb',
        action: EditAction.register,
        account: 'production',
        secret: 'demo/app/api-AbCdEf',
        periodDays: 90,
        nextDate: DateTime.utc(2027, 4, 2),
      ),
    );

    expect(h.edits.first.keys, <String>{
      'edit_id',
      'action',
      'account',
      'secret',
      'version',
      'reason',
    });
    expect(h.edits.last, <String, Object?>{
      'edit_id': '00000000-0000-4000-8000-0000000000bb',
      'action': 'register',
      'account': 'production',
      'secret': 'demo/app/api-AbCdEf',
      'period_days': 90,
      'next_date': '2027-04-02',
    });
  });

  testWidgets('a code of a refusal says that nothing was saved', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await h.signedIn();

    for (final (int status, String code) in <(int, String)>[
      (400, 'bad_request'),
      (400, 'date_invalid'),
      (400, 'reason_invalid'),
      (403, 'no_access'),
      (404, 'secret_not_available'),
      (409, 'not_changeable'),
      (409, 'already_registered'),
      (409, 'changed_meanwhile'),
      (503, 'access_not_verified'),
      (503, 'account_not_available'),
      (503, 'not_recorded'),
      (429, 'too_many_requests'),
    ]) {
      h.editAnswers.add((_) => Harness.error(status, code)(''));
      final EditOutcome outcome = await h.api.editRenewal(removal());

      expect(
        outcome,
        isA<EditNotSaved>()
            .having((EditNotSaved o) => o.code, 'code', code)
            .having((EditNotSaved o) => o.checkAccess, 'access', status == 403),
        reason: code,
      );
    }
  });

  testWidgets('not_confirmed and an error 500 are not sent again', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await h.signedIn();

    for (final (int status, String code) in <(int, String)>[
      (503, 'not_confirmed'),
      (500, 'internal_error'),
    ]) {
      h.editAnswers.add((_) => Harness.error(status, code)(''));
      expect(await h.api.editRenewal(removal()), isA<EditNotConfirmed>());
    }
    expect(h.edits, hasLength(2));
  });

  testWidgets('a first answer lost sends the same body once more', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await h.signedIn();
    h.editAnswers.add(lost);

    expect(await send(tester, h), isA<EditSaved>());
    final List<http.Request> sent = h.to('/api/renewals').toList();
    expect(sent, hasLength(2));
    expect(sent.last.body, sent.first.body);
  });

  testWidgets('the second try never says that nothing was saved', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await h.signedIn();

    for (final (int status, String code) in <(int, String)>[
      (409, 'changed_meanwhile'),
      (503, 'not_recorded'),
      (400, 'bad_request'),
      (504, 'gateway'),
    ]) {
      h.editAnswers
        ..add(lost)
        ..add((_) => Harness.error(status, code)(''));
      expect(await send(tester, h), isA<EditNotConfirmed>(), reason: code);
    }
  });

  testWidgets('a session that ends while sending says so', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await h.signedIn();
    final Completer<http.Response> answer = Completer<http.Response>();
    h.editAnswers.add((_) => answer.future);

    Object? failure;
    unawaited(
      h.api
          .editRenewal(removal())
          .then<void>((_) {}, onError: (Object e) => failure = e),
    );
    await tester.pump();
    expect(h.api.pending, PendingChange.editInFlight);
    h.browser.elsewhere!();
    answer.complete(http.Response(jsonEncode(<String, Object?>{}), 200));
    await tester.pump(const Duration(seconds: 1));

    expect(failure, isNotNull);
    expect(h.api.pending, PendingChange.none);
  });

  testWidgets('the example of the history is read, as an edit', (
    WidgetTester tester,
  ) async {
    final HistoryRecord r = HistoryRecord.fromJson(editRow(2, 'edit'));

    expect(r.kind, RecordKind.renewal);
    expect(r.action, 'edit');
    expect(r.periodAfter, 60);
    expect(r.dateBefore, DateTime.utc(2027, 1, 14));
    expect(
      HistoryRecord.fromJson(historyRow(1, 'changed')).kind,
      RecordKind.change,
    );
    final HistoryRecord registered = HistoryRecord.fromJson(
      editRow(
        3,
        'register',
        reason: null,
        periodBefore: null,
        dateBefore: null,
      ),
    );
    expect(registered.periodBefore, isNull);
    expect(registered.dateBefore, isNull);
  });
}
