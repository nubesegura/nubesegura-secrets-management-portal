@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/api/api_client.dart';

import '../support/fakes.dart';
import '../support/screens.dart';

/// Brings the screen to a state of the brief.
typedef Reach = Future<void> Function(WidgetTester tester, Harness h);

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
  Future<void> golden(
    WidgetTester tester,
    String name,
    Reach reach, {
    required Size size,
    required ThemeMode mode,
  }) async {
    final Harness h = Harness();
    // The accounts are read at login, so this state is set before.
    if (name.startsWith('secrets_no_accounts')) {
      h.accounts = <Map<String, String>>[];
    }
    await open(tester, h, size: size, mode: mode);
    await reach(tester, h);
    // Without the blink of the cursor.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pumpAndSettle();

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('images/$name.png'),
    );
  }

  const Map<String, Size> devices = <String, Size>{'phone': phone, 'web': web};
  for (final MapEntry<String, Reach> screen in _screens.entries) {
    for (final MapEntry<String, Size> device in devices.entries) {
      for (final ThemeMode mode in <ThemeMode>[
        ThemeMode.light,
        ThemeMode.dark,
      ]) {
        final String name = '${screen.key}_${device.key}_${mode.name}';
        testWidgets(
          name,
          (WidgetTester tester) => golden(
            tester,
            name,
            screen.value,
            size: device.value,
            mode: mode,
          ),
        );
      }
    }
  }

  testWidgets('change_one_key_phone_large_text', (WidgetTester tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await golden(
      tester,
      'change_one_key_phone_large_text',
      _screens['change_one_key']!,
      size: phone,
      mode: ThemeMode.light,
    );
  });
}
