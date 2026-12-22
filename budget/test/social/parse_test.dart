import 'package:budget/social/models/parse.dart';
import 'package:budget/social/repository/splitEngine.dart' show SplitMode;
import 'package:flutter_test/flutter_test.dart';

/// Unit tests for the Supabase-row parse helpers (budget/lib/social/models/parse.dart).
///
/// These helpers normalise the loosely-typed JSON Supabase returns (numeric as
/// num OR String, timestamptz as ISO string, uuids/enums as Strings). The key
/// release property is that a single malformed row must NOT throw and blank a
/// whole list/screen — so the "money" and "date" helpers are deliberately
/// tolerant. These tests lock that behaviour in.
void main() {
  group('asString / asStringOrNull', () {
    test('null-safe', () {
      expect(asString(null), '');
      expect(asStringOrNull(null), isNull);
    });
    test('coerces non-strings', () {
      expect(asString(42), '42');
      expect(asStringOrNull(true), 'true');
    });
  });

  group('asMoney (tolerant, defaults to 0)', () {
    test('parses num and numeric string', () {
      expect(asMoney(12.5), 12.5);
      expect(asMoney(0), 0);
      expect(asMoney('30.00'), 30.0);
      expect(asMoney(7), 7.0);
    });
    test('null -> 0', () => expect(asMoney(null), 0));
    test('malformed string -> 0 (does not throw)', () {
      expect(asMoney('not-a-number'), 0);
      expect(asMoney(''), 0);
      expect(asMoney('12.3.4'), 0);
    });
  });

  group('asMoneyOrNull', () {
    test('null and malformed -> null', () {
      expect(asMoneyOrNull(null), isNull);
      expect(asMoneyOrNull('nope'), isNull);
    });
    test('valid -> value', () {
      expect(asMoneyOrNull('5.25'), 5.25);
      expect(asMoneyOrNull(9), 9.0);
    });
  });

  group('asNumOrNull', () {
    test('null / malformed -> null; valid -> num', () {
      expect(asNumOrNull(null), isNull);
      expect(asNumOrNull('x'), isNull);
      expect(asNumOrNull('3'), 3);
      expect(asNumOrNull(2.5), 2.5);
    });
  });

  group('asBool', () {
    test('truthy forms', () {
      expect(asBool(true), isTrue);
      expect(asBool('true'), isTrue);
      expect(asBool(1), isTrue);
    });
    test('falsy forms', () {
      expect(asBool(false), isFalse);
      expect(asBool('false'), isFalse);
      expect(asBool(0), isFalse);
      expect(asBool(null), isFalse);
    });
  });

  group('asDateOrNull / asDate (tolerant)', () {
    test('parses ISO-8601', () {
      final d = asDateOrNull('2026-07-19T12:34:56Z');
      expect(d, isNotNull);
      expect(d!.toUtc().year, 2026);
      expect(d.toUtc().month, 7);
    });
    test('null / empty -> null', () {
      expect(asDateOrNull(null), isNull);
      expect(asDateOrNull(''), isNull);
    });
    test('malformed -> null (does not throw)', () {
      expect(asDateOrNull('not-a-date'), isNull);
    });
    test('asDate falls back to epoch on absent/malformed', () {
      expect(asDate(null).millisecondsSinceEpoch, 0);
      expect(asDate('garbage').millisecondsSinceEpoch, 0);
    });
  });

  group('asEnum (name match, fallback on unknown)', () {
    test('matches by name', () {
      expect(asEnum('percent', SplitMode.values, SplitMode.equal),
          SplitMode.percent);
      expect(asEnum('itemized', SplitMode.values, SplitMode.equal),
          SplitMode.itemized);
    });
    test('unknown / null -> fallback', () {
      expect(asEnum('bogus', SplitMode.values, SplitMode.equal),
          SplitMode.equal);
      expect(asEnum(null, SplitMode.values, SplitMode.shares),
          SplitMode.shares);
    });
  });

  group('money minor-unit conversion', () {
    test('round-trips at the persistence boundary', () {
      expect(moneyToMinor(30.00), 3000);
      expect(moneyToMinor(0.1), 10);
      expect(moneyToMinor(12.345), 1235); // banker-agnostic round-half-up
      expect(minorToMoney(3000), 30.0);
      expect(minorToMoney(1), 0.01);
    });
  });
}
