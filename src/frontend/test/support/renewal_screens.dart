import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'screens.dart';

Future<void> openRenewals(
  WidgetTester tester,
  Harness h, {
  Size size = web,
}) async {
  await open(tester, h, size: size);
  // The menu, and not the title of a screen.
  await tapText(tester, 'Renewals');
}

/// Brings into view a row that the list has not built yet.
Future<void> scrollToText(WidgetTester tester, String text) =>
    tester.scrollUntilVisible(
      find.text(text),
      100,
      scrollable: find.byType(Scrollable).first,
    );

/// Lets the wait before a repetition pass.
Future<void> waitRetry(WidgetTester tester) async {
  await tester.pump(const Duration(seconds: 2));
  await tester.pumpAndSettle();
}
