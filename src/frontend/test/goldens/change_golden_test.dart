@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/api/api_client.dart';

import '../support/fakes.dart';
import '../support/golden.dart';
import '../support/screens.dart';

Future<void> _send(WidgetTester tester) async {
  await openSecret(tester);
  await writeChange(tester);
  await tapText(tester, 'Review change');
  await tapText(tester, 'Change secret');
}

final Map<String, Reach> _screens = <String, Reach>{
  'secrets_data': (WidgetTester tester, Harness h) => chooseAccount(tester),
  'secrets_no_accounts': (WidgetTester tester, Harness h) async {},
  'secrets_account_not_available': (WidgetTester tester, Harness h) async {
    h.listStatus = 503;
    await chooseAccount(tester);
  },
  'change_one_key': (WidgetTester tester, Harness h) async {
    await openSecret(tester);
    await writeChange(tester);
  },
  'change_errors': (WidgetTester tester, Harness h) async {
    await openSecret(tester);
    await tapText(tester, 'Whole JSON');
    await write(tester, 'value', '{\n  "a": "x"\n  "b": "y"\n}');
    await write(tester, 'reason', 'too short');
    await tapText(tester, 'Review change');
  },
  'review_production': (WidgetTester tester, Harness h) async {
    await openSecret(tester);
    await writeChange(tester);
    await tapText(tester, 'Review change');
  },
  'result_changed': (WidgetTester tester, Harness h) => _send(tester),
  'result_next_date': (WidgetTester tester, Harness h) async {
    h.answers.add(
      Harness.result(
        'changed',
        renewal: <String, String>{
          'status': 'updated',
          'next_date': dayFromToday(90),
        },
      ),
    );
    await _send(tester);
  },
  'result_date_not_updated': (WidgetTester tester, Harness h) async {
    h.answers.add(
      Harness.result(
        'changed',
        renewal: <String, String>{'status': 'not_updated'},
      ),
    );
    await _send(tester);
  },
  'history_results': (WidgetTester tester, Harness h) =>
      tapText(tester, 'History'),
  'history_record': (WidgetTester tester, Harness h) async {
    await tapText(tester, 'History');
    await tester.tap(
      find.byType(ListTile).at(tester.view.physicalSize == web ? 2 : 1),
    );
    await tester.pumpAndSettle();
  },
  'result_unknown': (WidgetTester tester, Harness h) async {
    for (int i = 0; i < 2; i++) {
      h.answers.add((_) async => http.Response('', 504));
    }
    await _send(tester);
    await tester.pump(ApiClient.retryWait);
    await tester.pumpAndSettle();
  },
};

void main() {
  goldens(
    _screens,
    // The accounts are read at login, so this state is set before.
    arrange: (String name, Harness h) {
      if (name.startsWith('secrets_no_accounts')) {
        h.accounts = <Map<String, String>>[];
      }
    },
  );

  largeTextGolden('change_one_key', _screens['change_one_key']!);
}
