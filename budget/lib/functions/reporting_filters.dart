class HalfOpenDateRange {
  const HalfOpenDateRange({
    required this.start,
    required this.endExclusive,
  });

  final DateTime start;
  final DateTime endExclusive;

  bool contains(DateTime timestamp) =>
      !timestamp.isBefore(start) && timestamp.isBefore(endExclusive);
}

/// Pure query-boundary, exact-ID matching, regex-escaping, and finite numeric
/// parsing helpers (`F-041`, `F-046`, `F-051`).
class ReportingFilters {
  ReportingFilters._();

  /// Normalizes `[startDay, endInclusive]` to half-open `[00:00:00, nextDay 00:00:00)`.
  static HalfOpenDateRange halfOpenDayRange(
    DateTime startDay,
    DateTime endInclusive,
  ) {
    final DateTime normalizedStart =
        DateTime(startDay.year, startDay.month, startDay.day);
    final DateTime normalizedEndExclusive = DateTime(
      endInclusive.year,
      endInclusive.month,
      endInclusive.day + 1,
    );
    return HalfOpenDateRange(
      start: normalizedStart,
      endExclusive: normalizedEndExclusive,
    );
  }

  /// Exact ID membership avoiding substring collisions (`"1"` matching `"10"`).
  static bool containsExactId(Iterable<String>? ids, String? candidateId) {
    if (ids == null || candidateId == null) return false;
    for (final String id in ids) {
      if (id == candidateId) return true;
    }
    return false;
  }

  /// Safely compiles user search queries as literal patterns.
  static RegExp literalRegExp(String query, {bool caseSensitive = false}) {
    return RegExp(RegExp.escape(query), caseSensitive: caseSensitive);
  }

  /// Parses finite user-entered amounts (rejecting `NaN`, `Infinity`, overflow)
  /// and supports both US (`1,234.56`) and European (`1.234,56` / `-45,50`) decimals.
  static double? parseFiniteAmount(String raw) {
    String cleaned = raw.trim().replaceAll(RegExp(r'\s+'), '');
    if (cleaned.isEmpty) return null;

    final int lastComma = cleaned.lastIndexOf(',');
    final int lastDot = cleaned.lastIndexOf('.');

    if (lastComma != -1 && lastDot != -1) {
      if (lastComma > lastDot) {
        // European grouping + comma decimal: "1.234,56" -> "1234.56"
        cleaned = cleaned.replaceAll('.', '').replaceAll(',', '.');
      } else {
        // US grouping + dot decimal: "1,234.56" -> "1234.56"
        cleaned = cleaned.replaceAll(',', '');
      }
    } else if (lastComma != -1) {
      final int commaCount = ','.allMatches(cleaned).length;
      if (commaCount > 1) {
        cleaned = cleaned.replaceAll(',', '');
      } else {
        final String tail = cleaned.substring(lastComma + 1);
        final String head = cleaned.substring(0, lastComma).replaceAll(RegExp(r'^[+-]'), '');
        if (tail.length != 3 || head == '0') {
          cleaned = cleaned.replaceAll(',', '.');
        } else {
          cleaned = cleaned.replaceAll(',', '');
        }
      }
    }

    final double? parsed = double.tryParse(cleaned);
    if (parsed == null || !parsed.isFinite) return null;
    return parsed;
  }
}
