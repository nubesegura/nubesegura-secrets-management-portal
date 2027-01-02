import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fakes.dart';
import 'screens.dart';

/// Brings the screen to a state of a brief.
typedef Reach = Future<void> Function(WidgetTester tester, Harness h);

/// Sets what the server says before the login.
typedef Arrange = void Function(String name, Harness h);

const Map<String, Size> _devices = <String, Size>{'phone': phone, 'web': web};

Future<void> _golden(
  WidgetTester tester,
  String name,
  Reach reach, {
  required Size size,
  required ThemeMode mode,
  Arrange? arrange,
}) async {
  final Harness h = Harness();
  arrange?.call(name, h);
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

/// One image of every screen on each device, light and dark.
void goldens(Map<String, Reach> screens, {Arrange? arrange}) {
  for (final MapEntry<String, Reach> screen in screens.entries) {
    for (final MapEntry<String, Size> device in _devices.entries) {
      for (final ThemeMode mode in <ThemeMode>[
        ThemeMode.light,
        ThemeMode.dark,
      ]) {
        final String name = '${screen.key}_${device.key}_${mode.name}';
        testWidgets(
          name,
          (WidgetTester tester) => _golden(
            tester,
            name,
            screen.value,
            size: device.value,
            mode: mode,
            arrange: arrange,
          ),
        );
      }
    }
  }
}

/// A phone with the text at 200 %.
void largeTextGolden(String screen, Reach reach, {Arrange? arrange}) {
  final String name = '${screen}_phone_large_text';
  testWidgets(name, (WidgetTester tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _golden(
      tester,
      name,
      reach,
      size: phone,
      mode: ThemeMode.light,
      arrange: arrange,
    );
  });
}
