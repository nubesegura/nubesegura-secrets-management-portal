@Tags(<String>['golden'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../support/fakes.dart';

void main() {
  const Map<String, Size> devices = <String, Size>{
    'phone': Size(412, 915),
    'web': Size(1280, 800),
  };

  for (final MapEntry<String, Size> device in devices.entries) {
    for (final ThemeMode mode in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
      final String name = 'no_access_${device.key}_${mode.name}';
      testWidgets(name, (WidgetTester tester) async {
        tester.view.physicalSize = device.value;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final Harness h = Harness(access: 'none');
        await h.signedIn();
        await tester.pumpWidget(h.app(mode));
        await tester.pumpAndSettle();

        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('images/$name.png'),
        );
      });
    }
  }
}
