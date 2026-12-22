import 'package:budget/functions/reporting_filters.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('ReportingFilters', () {
    test('uses half-open day bounds [start, endExclusive) so end-of-day rows are never dropped',
        () {
      final range = ReportingFilters.halfOpenDayRange(
        DateTime(2026, 3, 1, 15, 20),
        DateTime(2026, 3, 31, 0, 0),
      );
      expect(range.start, DateTime(2026, 3, 1, 0, 0, 0));
      expect(range.endExclusive, DateTime(2026, 4, 1, 0, 0, 0));

      expect(range.contains(DateTime(2026, 3, 1, 0, 0, 0)), isTrue);
      expect(range.contains(DateTime(2026, 3, 31, 23, 59, 59, 999)), isTrue);
      expect(range.contains(DateTime(2026, 4, 1, 0, 0, 0)), isFalse);
      expect(range.contains(DateTime(2026, 2, 28, 23, 59, 59)), isFalse);
    });

    test('matches exact budget/category IDs instead of substring collision ("1" vs "10")',
        () {
      final excluded = <String>['10', '25'];
      expect(ReportingFilters.containsExactId(excluded, '1'), isFalse);
      expect(ReportingFilters.containsExactId(excluded, '0'), isFalse);
      expect(ReportingFilters.containsExactId(excluded, '10'), isTrue);
      expect(ReportingFilters.containsExactId(null, '10'), isFalse);
    });

    test('escapes regex metacharacters safely in search queries', () {
      final pattern = ReportingFilters.literalRegExp(r'Cafe (NYC) + $5.00 [tax]');
      expect(pattern.hasMatch(r'Bought coffee at Cafe (NYC) + $5.00 [tax]'), isTrue);
      expect(pattern.hasMatch('Bought coffee at Cafe NYC'), isFalse);
    });

    test('parseFiniteAmount rejects NaN/Infinity/overflow and handles European & US decimals',
        () {
      expect(ReportingFilters.parseFiniteAmount('NaN'), isNull);
      expect(ReportingFilters.parseFiniteAmount('Infinity'), isNull);
      expect(ReportingFilters.parseFiniteAmount('-Infinity'), isNull);
      expect(ReportingFilters.parseFiniteAmount('9' * 310), isNull);
      expect(ReportingFilters.parseFiniteAmount(''), isNull);

      expect(ReportingFilters.parseFiniteAmount('1234.56'), 1234.56);
      expect(ReportingFilters.parseFiniteAmount('1,234.56'), 1234.56);
      expect(ReportingFilters.parseFiniteAmount('1.234,56'), 1234.56);
      expect(ReportingFilters.parseFiniteAmount('-45,50'), -45.5);
    });
  });
}
