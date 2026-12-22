import 'package:budget/functions/recurrence_math.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('RecurrenceMath', () {
    test('clamps month-end dates instead of spilling into next month', () {
      // Jan 31 + 1 month -> Feb 28 (non-leap 2026)
      expect(
        RecurrenceMath.addMonthsClamped(DateTime(2026, 1, 31, 9, 30), 1),
        DateTime(2026, 2, 28, 9, 30),
      );
      // Jan 31 + 1 month -> Feb 29 (leap 2024)
      expect(
        RecurrenceMath.addMonthsClamped(DateTime(2024, 1, 31, 14, 15), 1),
        DateTime(2024, 2, 29, 14, 15),
      );
      // Mar 31 + 1 month -> Apr 30
      expect(
        RecurrenceMath.addMonthsClamped(DateTime(2026, 3, 31), 1),
        DateTime(2026, 4, 30),
      );
      // Yearly Feb 29 2024 + 12 months -> Feb 28 2025
      expect(
        RecurrenceMath.addMonthsClamped(DateTime(2024, 2, 29), 12),
        DateTime(2025, 2, 28),
      );
    });

    test('evaluates endDate inclusively by calendar date', () {
      final end = DateTime(2026, 3, 31, 0, 0, 0);
      // Occurrence on the exact final day at 18:45 must NOT be treated as past endDate
      expect(
        RecurrenceMath.isAfterEndDateInclusive(
          DateTime(2026, 3, 31, 18, 45),
          end,
        ),
        isFalse,
      );
      // Next calendar day at midnight IS past endDate
      expect(
        RecurrenceMath.isAfterEndDateInclusive(
          DateTime(2026, 4, 1, 0, 0),
          end,
        ),
        isTrue,
      );
      expect(
        RecurrenceMath.isAfterEndDateInclusive(DateTime(2026, 4, 1), null),
        isFalse,
      );
    });

    test('guards budgetTotalDays against zero denominator on 1-day budgets', () {
      expect(
        RecurrenceMath.budgetTotalDays(
          DateTime(2026, 5, 1),
          DateTime(2026, 5, 1),
        ),
        1,
      );
      expect(
        RecurrenceMath.budgetTotalDays(
          DateTime(2026, 5, 1),
          DateTime(2026, 5, 10),
        ),
        10,
      );
    });
  });
}
