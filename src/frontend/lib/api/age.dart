/// The time of now, replaced in the tests.
typedef Clock = DateTime Function();

enum AgeUnit { minutes, hours, days, months, years }

typedef Age = ({AgeUnit unit, int count});

/// How long ago [then] was, the same in every time zone. No minutes means less
/// than one, also for a time ahead of [now], as with a slow clock of the device.
Age ageOf(DateTime then, DateTime now) {
  final DateTime from = then.toUtc();
  final DateTime to = now.toUtc();
  final Duration elapsed = to.difference(from);
  if (elapsed.inMinutes < 1) return (unit: AgeUnit.minutes, count: 0);
  if (elapsed.inHours < 1) {
    return (unit: AgeUnit.minutes, count: elapsed.inMinutes);
  }
  if (elapsed.inDays < 1) return (unit: AgeUnit.hours, count: elapsed.inHours);
  // Months and years go by the calendar of UTC.
  final int months =
      (to.year - from.year) * 12 +
      to.month -
      from.month -
      (to.day < from.day ? 1 : 0);
  if (months >= 12) return (unit: AgeUnit.years, count: months ~/ 12);
  if (months >= 1) return (unit: AgeUnit.months, count: months);
  return (unit: AgeUnit.days, count: elapsed.inDays);
}
