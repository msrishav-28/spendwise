import 'dart:math';

import 'package:budget/social/repository/splitEngine.dart';
import 'package:flutter_test/flutter_test.dart';

/// Helper: sum of all owed amounts.
int _sum(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

void main() {
  group('splitEqual', () {
    test('distributes indivisible remainder deterministically', () {
      final r = splitEqual(1000, ['a', 'b', 'c']);
      expect(_sum(r), 1000);
      expect(r, {'a': 334, 'b': 333, 'c': 333}); // extra cent to lowest id
    });

    test('divides evenly when possible', () {
      final r = splitEqual(1000, ['a', 'b', 'c', 'd']);
      expect(r, {'a': 250, 'b': 250, 'c': 250, 'd': 250});
    });

    test('single participant owes everything', () {
      expect(splitEqual(999, ['solo']), {'solo': 999});
    });

    test('throws with no participants', () {
      expect(() => splitEqual(100, []), throwsA(isA<SplitException>()));
    });
  });

  group('splitExact', () {
    test('returns the provided amounts when they sum to total', () {
      expect(splitExact(1000, {'a': 600, 'b': 400}), {'a': 600, 'b': 400});
    });

    test('throws when amounts do not sum to total', () {
      expect(() => splitExact(1000, {'a': 600, 'b': 300}),
          throwsA(isA<SplitException>()));
    });
  });

  group('splitPercent', () {
    test('splits by clean percentages', () {
      final r = splitPercent(1000, {'a': 50, 'b': 50});
      expect(r, {'a': 500, 'b': 500});
    });

    test('handles rounding so the result still sums to total', () {
      final r = splitPercent(1000, {'a': 33.34, 'b': 33.33, 'c': 33.33});
      expect(_sum(r), 1000);
    });

    test('throws when percentages do not sum to 100', () {
      expect(() => splitPercent(1000, {'a': 50, 'b': 40}),
          throwsA(isA<SplitException>()));
    });
  });

  group('splitShares', () {
    test('splits by weights', () {
      expect(splitShares(1000, {'a': 1, 'b': 1, 'c': 2}),
          {'a': 250, 'b': 250, 'c': 500});
    });

    test('handles indivisible weights and sums to total', () {
      final r = splitShares(1000, {'a': 1, 'b': 2});
      expect(_sum(r), 1000);
    });

    test('throws when total shares is zero', () {
      expect(() => splitShares(1000, {'a': 0, 'b': 0}),
          throwsA(isA<SplitException>()));
    });
  });

  group('splitAdjustment', () {
    test('adds adjustment on top of an equal split of the remainder', () {
      final r = splitAdjustment(3000, ['a', 'b', 'c'], {'a': 600});
      expect(r, {'a': 1400, 'b': 800, 'c': 800});
      expect(_sum(r), 3000);
    });

    test('always sums to total even with multiple adjustments', () {
      final r = splitAdjustment(5000, ['a', 'b', 'c', 'd'],
          {'a': 300, 'c': -150});
      expect(_sum(r), 5000);
    });
  });

  group('combineLineItems (itemized)', () {
    test('sums per-user across line items', () {
      final combined = combineLineItems([
        {'a': 500, 'b': 500}, // item 1: 1000 split equally
        {'a': 1000}, // item 2: 1000 all to a
      ]);
      expect(combined, {'a': 1500, 'b': 500});
      expect(_sum(combined), 2000);
    });
  });

  group('property: every mode sums EXACTLY to the total', () {
    test('random inputs across equal / shares / adjustment', () {
      final rng = Random(42);
      for (var i = 0; i < 2000; i++) {
        final total = rng.nextInt(1000000); // up to 10,000.00
        final n = 1 + rng.nextInt(8);
        final ids = [for (var k = 0; k < n; k++) 'u$k'];

        expect(_sum(splitEqual(total, ids)), total,
            reason: 'equal failed for total=$total n=$n');

        final shares = {for (final id in ids) id: 1 + rng.nextInt(10)};
        expect(_sum(splitShares(total, shares)), total,
            reason: 'shares failed for total=$total shares=$shares');

        final adj = {for (final id in ids) id: rng.nextInt(2000) - 1000};
        expect(_sum(splitAdjustment(total, ids, adj)), total,
            reason: 'adjustment failed for total=$total adj=$adj');
      }
    });
  });
}
