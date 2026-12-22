import 'dart:math' as math;

/// Pure date-arithmetic helpers preventing month-end drift (`F-036`),
/// off-by-one `endDate` cutoffs, and 1-day budget division-by-zero (`F-040`).
class RecurrenceMath {
  RecurrenceMath._();

  /// Returns the number of calendar days in [month] of [year].
  static int daysInMonth(int year, int month) {
    final int normalizedYear = year + ((month - 1) ~/ 12);
    final int normalizedMonth = ((month - 1) % 12) + 1;
    // Day 0 of month N+1 is the last day of month N.
    return DateTime(normalizedYear, normalizedMonth + 1, 0).day;
  }

  /// Adds [monthOffset] months while clamping `day` to the target month's last
  /// day (`Jan 31 + 1 month -> Feb 28/29`, not `Mar 3`).
  static DateTime addMonthsClamped(DateTime date, int monthOffset) {
    final int totalMonths = (date.year * 12) + (date.month - 1) + monthOffset;
    final int targetYear = totalMonths ~/ 12;
    final int targetMonth = (totalMonths % 12) + 1;
    final int clampedDay = math.min(
      date.day,
      daysInMonth(targetYear, targetMonth),
    );
    return DateTime(
      targetYear,
      targetMonth,
      clampedDay,
      date.hour,
      date.minute,
      date.second,
      date.millisecond,
      date.microsecond,
    );
  }

  /// Checks whether [candidate] falls strictly AFTER [endDate]'s calendar day
  /// so occurrences on `endDate` at any time-of-day are preserved inclusively.
  static bool isAfterEndDateInclusive(DateTime candidate, DateTime? endDate) {
    if (endDate == null) return false;
    final DateTime candidateDay =
        DateTime(candidate.year, candidate.month, candidate.day);
    final DateTime endDay = DateTime(endDate.year, endDate.month, endDate.day);
    return candidateDay.isAfter(endDay);
  }

  /// Inclusive calendar-day span between [start] and [end], clamped to `>= 1`
  /// so 1-day periods never cause division-by-zero in daily allowance charts.
  static int budgetTotalDays(DateTime start, DateTime end) {
    final DateTime startDay = DateTime(start.year, start.month, start.day);
    final DateTime endDay = DateTime(end.year, end.month, end.day);
    final int diffDays = endDay.difference(startDay).inDays + 1;
    return diffDays < 1 ? 1 : diffDays;
  }
}
