import 'package:flutter_test/flutter_test.dart';
import 'package:secrets_portal/api/age.dart';

import 'support/fakes.dart';
import 'support/screens.dart';

void main() {
  test('the age is the time elapsed, then months and years', () {
    final DateTime now = DateTime.utc(2027, 3, 15, 12);
    Age after(Duration elapsed) => ageOf(now.subtract(elapsed), now);
    Age since(int year, int month, int day) =>
        ageOf(DateTime.utc(year, month, day), now);

    const Age justNow = (unit: AgeUnit.minutes, count: 0);
    expect(after(const Duration(days: -2)), justNow);
    expect(after(const Duration(seconds: 59)), justNow);
    expect(after(const Duration(minutes: 1)), (
      unit: AgeUnit.minutes,
      count: 1,
    ));
    expect(after(const Duration(minutes: 59)), (
      unit: AgeUnit.minutes,
      count: 59,
    ));
    expect(after(const Duration(hours: 1)), (unit: AgeUnit.hours, count: 1));
    expect(after(const Duration(hours: 23, minutes: 59)), (
      unit: AgeUnit.hours,
      count: 23,
    ));
    expect(after(const Duration(hours: 47)), (unit: AgeUnit.days, count: 1));
    expect(since(2027, 2, 16), (unit: AgeUnit.days, count: 27));
    expect(since(2027, 2, 15), (unit: AgeUnit.months, count: 1));
    expect(since(2026, 3, 16), (unit: AgeUnit.months, count: 11));
    expect(since(2026, 3, 15), (unit: AgeUnit.years, count: 1));
    expect(since(2024, 1, 1), (unit: AgeUnit.years, count: 3));
  });

  testWidgets('the list and the open secret say how old the last change is', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h, size: web);
    await chooseAccount(tester);
    expect(find.text('Last change (UTC)'), findsOneWidget);
    expect(find.text('30 Dec 2026 · 1 day ago'), findsOneWidget);
    expect(find.text('12 Dec 2026 · 19 days ago'), findsOneWidget);

    await tapText(tester, 'demo/app/database');
    expect(
      find.text('Last change 30 Dec 2026 09:12 UTC · 1 day ago'),
      findsOneWidget,
    );
  });

  testWidgets('a secret without a date says nothing of it', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness()
      ..secrets = <Map<String, Object?>>[
        secretRow('demo/app/database', 'Demo database', null),
      ];
    await open(tester, h);
    await openSecret(tester);
    expect(find.textContaining('Last change'), findsNothing);
  });

  testWidgets('after a change the new date is shown', (
    WidgetTester tester,
  ) async {
    final Harness h = Harness();
    await open(tester, h);
    await openSecret(tester);
    await writeChange(tester);
    await tapText(tester, 'Review change');
    h.secrets = <Map<String, Object?>>[
      secretRow('demo/app/database', 'Demo database', '2026-12-31T23:59:30Z'),
    ];
    await tapText(tester, 'Change secret');
    await tapText(tester, 'Back to secrets');
    expect(
      find.text('Demo database\nLast change (UTC) 31 Dec 2026 · just now'),
      findsOneWidget,
    );

    await tapText(tester, 'demo/app/database');
    expect(
      find.text('Last change 31 Dec 2026 23:59 UTC · just now'),
      findsOneWidget,
    );
  });
}
