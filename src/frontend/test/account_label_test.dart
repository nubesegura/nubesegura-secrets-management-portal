import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'support/fakes.dart';
import 'support/screens.dart';

const String production = 'Demo production - 210987654321';

void main() {
  testWidgets('an account reads as its name and its ID', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h, size: web);
    await openSecret(tester);
    expect(find.text('$production - Production'), findsOneWidget);
    await writeChange(tester);
    await tapText(tester, 'Review change');
    expect(find.text('$production - Production'), findsNWidgets(2));

    await tapText(tester, 'Back');
    await tapText(tester, 'Cancel');
    await tapText(tester, 'Leave');
    await tapText(tester, 'History');
    expect(find.text(production), findsNWidgets(4));
    await tapText(tester, '31 Dec 2026 15:04 UTC');
    expect(find.text(production), findsNWidgets(5));
  });

  testWidgets('a server that sends no ID leaves the name alone', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    for (final Map<String, String> account in h.accounts) {
      account.remove('account_id');
    }
    await open(tester, h, size: web);
    await chooseAccount(tester, 'Demo production');
    expect(find.text('Demo production'), findsOneWidget);
    expect(find.text('demo/app/database'), findsOneWidget);
  });

  testWidgets('an account that is no longer connected shows without ID', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()..accounts = <Map<String, String>>[];
    await open(tester, h, size: web);
    await tapText(tester, 'History');
    expect(find.text('production'), findsNWidgets(4));
  });

  testWidgets('a long account fits a narrow phone with large text', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final Harness h = Harness();
    await open(tester, h, size: const Size(320, 915));
    await chooseAccount(tester);
    // The whole text, on as many lines as it needs.
    expect(
      tester.getSize(find.text(production)).height,
      greaterThan(kMinInteractiveDimension),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('the history and its filters fit a narrow phone, large text', (
    WidgetTester tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester, Harness(), size: const Size(320, 915));
    await tapText(tester, 'History');
    expect(find.text(production), findsWidgets);
    expect(tester.takeException(), isNull);

    await tapText(tester, 'Filters');
    await tester.tap(find.byKey(const ValueKey<String>('Account')));
    await tester.pumpAndSettle();
    await tapText(tester, production);
    expect(find.text('Done'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
