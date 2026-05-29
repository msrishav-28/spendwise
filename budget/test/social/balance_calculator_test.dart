import 'dart:math';

import 'package:budget/social/repository/balanceCalculator.dart';
import 'package:flutter_test/flutter_test.dart';

int _sum(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

/// Apply transfers to a starting net map and return the resulting balances
/// (should be all-zero if the transfers fully settle the group).
Map<String, int> _applyTransfers(
    Map<String, int> net, List<Transfer> transfers) {
  final b = Map<String, int>.from(net);
  for (final t in transfers) {
    b[t.from] = (b[t.from] ?? 0) + t.amountMinor; // debtor pays -> net up
    b[t.to] = (b[t.to] ?? 0) - t.amountMinor; // creditor receives -> net down
  }
  return b;
}

void main() {
  group('computeNetBalances', () {
    test('single payer, equal owers', () {
      final net = computeNetBalances(
        paid: {'a': 3000},
        owed: {'a': 1000, 'b': 1000, 'c': 1000},
      );
      expect(net, {'a': 2000, 'b': -1000, 'c': -1000});
      expect(_sum(net), 0);
    });

    test('settlements move balances toward zero', () {
      // b owed 1000; b pays a 1000 to settle.
      final net = computeNetBalances(
        paid: {'a': 2000},
        owed: {'a': 1000, 'b': 1000},
        settlementsSent: {'b': 1000},
        settlementsReceived: {'a': 1000},
      );
      expect(net, {'a': 0, 'b': 0});
    });
  });

  group('simplifyDebts', () {
    test('two debtors, one creditor', () {
      final t = simplifyDebts({'a': 2000, 'b': -1000, 'c': -1000});
      expect(t.length, 2);
      expect(_applyTransfers({'a': 2000, 'b': -1000, 'c': -1000}, t),
          everyZero());
    });

    test('circular debt collapses to zero transfers', () {
      // a owed 0 net, b 0, c 0 once a cycle cancels out.
      final t = simplifyDebts({'a': 0, 'b': 0, 'c': 0});
      expect(t, isEmpty);
    });

    test('uses at most n-1 transfers', () {
      final net = {'a': 500, 'b': 300, 'c': -200, 'd': -600};
      final t = simplifyDebts(net);
      expect(t.length, lessThanOrEqualTo(net.length - 1));
      expect(_applyTransfers(net, t), everyZero());
    });
  });

  group('property: simplifyDebts always fully settles', () {
    test('random zero-sum balances settle to all-zero in <= n-1 transfers', () {
      final rng = Random(7);
      for (var i = 0; i < 1000; i++) {
        final n = 2 + rng.nextInt(7);
        final ids = [for (var k = 0; k < n; k++) 'u$k'];
        // Build a random zero-sum net: assign random values, fix last to balance.
        final net = <String, int>{};
        var running = 0;
        for (var k = 0; k < n - 1; k++) {
          final v = rng.nextInt(20000) - 10000;
          net[ids[k]] = v;
          running += v;
        }
        net[ids[n - 1]] = -running; // ensures sum == 0
        expect(_sum(net), 0);

        final transfers = simplifyDebts(net);
        expect(transfers.length, lessThanOrEqualTo(n - 1),
            reason: 'too many transfers for net=$net');
        final settled = _applyTransfers(net, transfers);
        expect(settled.values.every((v) => v == 0), isTrue,
            reason: 'did not fully settle net=$net -> $settled');
      }
    });
  });
}

/// Matcher: every value in a Map<String,int> is zero.
Matcher everyZero() => predicate<Map<String, int>>(
    (m) => m.values.every((v) => v == 0), 'all balances are zero');
