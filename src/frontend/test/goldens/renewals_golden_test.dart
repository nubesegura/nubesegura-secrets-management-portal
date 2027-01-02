@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fakes.dart';
import '../support/golden.dart';
import '../support/screens.dart';

/// Every state of a row: overdue, today, rotating, gone, not checked and not
/// connected.
void _everyState(String name, Harness h) {
  h.renewals = <Map<String, Object?>>[
    renewalRow('demo/app/database', -3),
    renewalRow('demo/app/api', 0, period: 30),
    renewalRow('demo/rds/main', 15, period: 60),
    renewalRow('demo/app/queue', 25, period: 180),
    renewalRow('demo/app/worker', 40, account: 'develop', period: 365),
    renewalRow('demo/app/old', 90, account: 'legacy'),
  ];
  h.listStatusOf['develop'] = 503;
  if (name.startsWith('renewals_register')) {
    h.secretsOf['production'] = <Map<String, Object?>>[
      ...h.secrets,
      secretRow('demo/app/mail', 'Demo mail', null),
    ];
  }
  if (name.startsWith('renewals_empty')) h.renewals.clear();
  if (name.startsWith('renewals_no_matches')) {
    h.renewals = <Map<String, Object?>>[renewalRow('demo/app/api', 200)];
  }
  if (name.startsWith('renewals_error')) h.renewalsStatus = 503;
  if (name.startsWith('renewals_auditor')) h.access = 'auditor';
  h.pages = <Map<String, Object?>>[
    historyPage(<Map<String, Object?>>[
      editRow(4, 'renew', periodAfter: 90, dateAfter: '2027-04-02'),
      editRow(3, 'remove', periodAfter: null, dateAfter: null),
      editRow(2, 'edit'),
      editRow(
        1,
        'register',
        reason: null,
        periodBefore: null,
        dateBefore: null,
      ),
      historyRow(1, 'changed', day: 30),
    ]),
  ];
}

Future<void> _renewals(WidgetTester tester, Harness h) =>
    tapText(tester, 'Renewals');

Future<void> _entry(WidgetTester tester, String name) async {
  await tapText(tester, 'Renewals');
  await tapText(tester, name);
}

Future<void> _edit(WidgetTester tester) async {
  await _entry(tester, 'demo/app/database');
  await tapText(tester, 'Edit');
  await write(tester, 'next date', dayFromToday(30));
  await write(tester, 'reason', 'The vendor moved the date');
}

final Map<String, Reach> _screens = <String, Reach>{
  'renewals_states': _renewals,
  'renewals_empty': _renewals,
  'renewals_no_matches': (WidgetTester tester, Harness h) async {
    await _renewals(tester, h);
    await tapText(tester, '15 days or less (0)');
  },
  'renewals_error': _renewals,
  'renewals_auditor': _renewals,
  'renewals_entry_overdue': (WidgetTester tester, Harness h) =>
      _entry(tester, 'demo/app/database'),
  'renewals_entry_gone': (WidgetTester tester, Harness h) =>
      _entry(tester, 'demo/app/queue'),
  'renewals_register': (WidgetTester tester, Harness h) async {
    await _renewals(tester, h);
    await tapText(tester, 'Register secret');
    await chooseAccount(tester);
    await tester.tap(find.byKey(const ValueKey<String>('secret')));
    await tester.pumpAndSettle();
    await tapText(tester, 'demo/app/mail');
  },
  'renewals_edit_error': (WidgetTester tester, Harness h) async {
    await _edit(tester);
    await write(tester, 'next date', dayFromToday(-1));
    await tapText(tester, 'Save');
  },
  'renewals_renew_error': (WidgetTester tester, Harness h) async {
    await _entry(tester, 'demo/app/database');
    await tapText(tester, 'Already renewed');
    await write(tester, 'renewed on', dayFromToday(1));
    await tapText(tester, 'Save');
  },
  'renewals_remove': (WidgetTester tester, Harness h) async {
    await _entry(tester, 'demo/app/database');
    await tapText(tester, 'Remove');
  },
  'renewals_changed_meanwhile': (WidgetTester tester, Harness h) async {
    await _edit(tester);
    h.editAnswers.add((_) => Harness.error(409, 'changed_meanwhile')(''));
    await tapText(tester, 'Save');
  },
  'history_edits': (WidgetTester tester, Harness h) =>
      tapText(tester, 'History'),
};

void main() {
  goldens(_screens, arrange: _everyState);
  largeTextGolden('renewals_states', _renewals, arrange: _everyState);
  largeTextGolden(
    'renewals_renew_error',
    _screens['renewals_renew_error']!,
    arrange: _everyState,
  );
}
