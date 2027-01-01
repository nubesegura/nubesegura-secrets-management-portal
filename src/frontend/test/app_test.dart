import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/app/app.dart';
import 'package:secrets_portal/config/app_config.dart';

void main() {
  testWidgets('a closed portal only says so', (WidgetTester tester) async {
    await tester.pumpWidget(
      PortalApp(config: const AppConfig.closed(), onRetry: () {}),
    );
    await tester.pumpAndSettle();

    expect(find.text('The portal is not open yet.'), findsOneWidget);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('a configuration that cannot be used offers to try again', (
    WidgetTester tester,
  ) async {
    int retries = 0;
    await tester.pumpWidget(PortalApp(config: null, onRetry: () => retries++));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Try again'));
    expect(retries, 1);
    expect(find.text('The portal is not open yet.'), findsNothing);
  });
}
