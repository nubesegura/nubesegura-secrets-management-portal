import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';

const Size phone = Size(412, 915);
const Size web = Size(1280, 800);

Future<void> open(
  WidgetTester tester,
  Harness h, {
  Size size = phone,
  ThemeMode mode = ThemeMode.light,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await h.signedIn();
  await tester.pumpWidget(h.app(mode));
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

Future<void> chooseAccount(
  WidgetTester tester, [
  String name = 'Demo production - 210987654321',
]) async {
  await tester.tap(find.byKey(const ValueKey<String>('account')));
  await tester.pumpAndSettle();
  await tapText(tester, name);
}

Future<void> openSecret(WidgetTester tester) async {
  await chooseAccount(tester);
  await tapText(tester, 'demo/app/database');
}

Future<void> write(WidgetTester tester, String field, String text) async {
  await tester.enterText(find.byKey(ValueKey<String>(field)), text);
  await tester.pumpAndSettle();
}

/// Writes a change of one key, ready to be reviewed.
Future<void> writeChange(WidgetTester tester) async {
  await tapText(tester, 'One key');
  await write(tester, 'key name', 'password');
  await write(tester, 'value', 'FAKE-new-value');
  await write(tester, 'reason', 'Monthly change of the demo password');
}
