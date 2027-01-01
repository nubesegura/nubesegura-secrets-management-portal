import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:secrets_portal/app/app.dart';
import 'package:secrets_portal/session/session.dart';

import 'support/fakes.dart';

Future<void> open(
  WidgetTester tester,
  Harness h, {
  String path = '/secrets',
  Size size = const Size(412, 915),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await h.signedIn(path);
  await tester.pumpWidget(h.app());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a closed portal only says so', (WidgetTester tester) async {
    await tester.pumpWidget(const PlainApp.closed());
    await tester.pumpAndSettle();

    expect(find.text('The portal is not open yet.'), findsOneWidget);
    expect(find.bySubtype<ButtonStyleButton>(), findsNothing);
    expect(find.byType(IconButton), findsNothing);
  });

  testWidgets('a configuration that cannot be used offers to try again', (
    WidgetTester tester,
  ) async {
    int retries = 0;
    await tester.pumpWidget(PlainApp.unavailable(onRetry: () => retries++));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Try again'));
    expect(retries, 1);
  });

  testWidgets('SecOps has both destinations, on a phone and on the web', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h);

    await tester.tap(find.text('History'));
    await tester.pumpAndSettle();
    expect('${h.session.phase}', '${SessionPhase.signedIn}');
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('an Auditor has only the history, without a menu', (
    WidgetTester tester,
  ) async {
    await open(tester, Harness(access: 'auditor'));

    expect(find.text('History'), findsOneWidget);
    expect(find.text('Secrets'), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
  });

  testWidgets('without a group there is only the message and sign out', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness(access: 'none');
    await open(tester, h);

    expect(
      find.text('Your user has no access to this portal. Contact SecOps.'),
      findsOneWidget,
    );
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('History'), findsNothing);
    await tester.tap(find.text('Sign out'));
    await tester.pump(const Duration(seconds: 1));
    expect(h.browser.left!.path, '/logout');
  });

  testWidgets('an access that cannot be checked shows no screen', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..status = 503
      ..errorCode = 'access_not_verified';
    await open(tester, h);
    expect(find.text('Your access could not be verified.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);

    h.status = 200;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('signed out and ended sessions offer to sign in', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h);
    await tester.tap(find.byTooltip('Account'));
    await tester.pumpAndSettle();
    expect(find.text('demo.user'), findsOneWidget);
    await tester.tapAt(Offset.zero);
    await tester.pumpAndSettle();

    h.browser.elsewhere!();
    await tester.pump(const Duration(seconds: 1));
    expect(
      find.text('Your session ended. Sign in to continue.'),
      findsOneWidget,
    );
    expect(find.byType(NavigationBar), findsNothing);
    await tester.tap(find.text('Sign in'));
    expect(h.browser.left!.path, '/oauth2/authorize');
  });

  testWidgets('no address of a session carries anything', (
    WidgetTester tester,
  ) async {
    await open(tester, Harness());
    final GoRouter router = GoRouter.of(
      tester.element(find.byType(NavigationBar)),
    );

    for (final String path in <String>['/history', '/secrets']) {
      router.go('$path?person=demo');
      await tester.pumpAndSettle();
      expect('${router.state.uri}', path);
    }
  });

  testWidgets('an idle session ends by time', (WidgetTester tester) async {
    final Harness h = Harness();
    await open(tester, h);

    h.now = h.now.add(Session.lifetime - const Duration(seconds: 1));
    await tester.pump(const Duration(minutes: 1));
    expect(find.byType(NavigationBar), findsOneWidget);

    h.now = h.now.add(const Duration(seconds: 1));
    await tester.pump(const Duration(minutes: 1));
    await tester.pump(const Duration(seconds: 1));

    expect(find.textContaining('Your session ended.'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(h.session.holdsTokens, isFalse);
  });
}
