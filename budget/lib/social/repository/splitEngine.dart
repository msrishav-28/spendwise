/// Pure split-math for Spendwise shared expenses.
///
/// All arithmetic is done in **integer minor units** (e.g. cents) to avoid
/// floating-point money errors. Every function GUARANTEES that the returned
/// per-user shares sum **exactly** to the expense total. No Flutter / IO deps,
/// so this is fast and trivial to unit-test.
///
/// See docs/05_SPLITWISE_FEATURES.md ("Split algorithms") and
/// docs/04_SUPABASE_BACKEND.md (the server-side sum-to-total trigger is the
/// backstop; this engine is the client-side source of correct splits).
library;

/// The Splitwise-equivalent split modes.
enum SplitMode { equal, exact, percent, shares, adjustment, itemized }

/// Thrown when split inputs are invalid (e.g. exact amounts that don't sum to
/// the total, percentages that don't add to 100, etc.).
class SplitException implements Exception {
  final String message;
  SplitException(this.message);
  @override
  String toString() => 'SplitException: $message';
}

/// Split [totalMinor] equally across [userIds]. Any indivisible remainder is
/// handed out one minor unit at a time, deterministically (ids sorted), so the
/// shares always sum to the total.
Map<String, int> splitEqual(int totalMinor, List<String> userIds) {
  _requireNonEmpty(userIds);
  final ideal = <String, double>{
    for (final id in userIds) id: totalMinor / userIds.length,
  };
  return _largestRemainder(totalMinor, ideal);
}

/// Each user owes an explicit [exactMinor] amount. Validates the amounts sum to
/// [totalMinor]; throws [SplitException] otherwise.
Map<String, int> splitExact(int totalMinor, Map<String, int> exactMinor) {
  _requireNonEmpty(exactMinor.keys);
  final sum = exactMinor.values.fold<int>(0, (a, b) => a + b);
  if (sum != totalMinor) {
    throw SplitException(
        'exact amounts sum to $sum but total is $totalMinor');
  }
  return Map<String, int>.from(exactMinor);
}

/// Split [totalMinor] by [percent] per user (each 0..100). Validates the
/// percentages sum to ~100; distributes rounding via the largest-remainder
/// method so the result sums to the total exactly.
Map<String, int> splitPercent(int totalMinor, Map<String, num> percent) {
  _requireNonEmpty(percent.keys);
  final sum = percent.values.fold<double>(0, (a, b) => a + b.toDouble());
  if ((sum - 100).abs() > 1e-6) {
    throw SplitException('percentages sum to $sum, expected 100');
  }
  final ideal = <String, double>{
    for (final e in percent.entries) e.key: totalMinor * e.value / 100.0,
  };
  return _largestRemainder(totalMinor, ideal);
}

/// Split [totalMinor] by integer/real [shares] (weights) per user.
Map<String, int> splitShares(int totalMinor, Map<String, num> shares) {
  _requireNonEmpty(shares.keys);
  final totalShares = shares.values.fold<double>(0, (a, b) => a + b.toDouble());
  if (totalShares <= 0) {
    throw SplitException('total shares must be > 0 (got $totalShares)');
  }
  final ideal = <String, double>{
    for (final e in shares.entries)
      e.key: totalMinor * e.value / totalShares,
  };
  return _largestRemainder(totalMinor, ideal);
}

/// Splitwise "by adjustment": each user owes an [adjustmentMinor] (which may be
/// negative) plus an equal share of whatever is left after the adjustments.
/// The result always sums to [totalMinor], for any set of adjustments.
///
/// Example: total 3000, users [a,b,c], adjustment {a: 600} ->
/// remainder 2400 split equally = 800 each; a owes 1400, b & c owe 800.
Map<String, int> splitAdjustment(
  int totalMinor,
  List<String> userIds,
  Map<String, int> adjustmentMinor,
) {
  _requireNonEmpty(userIds);
  final adjSum = adjustmentMinor.values.fold<int>(0, (a, b) => a + b);
  final remainder = totalMinor - adjSum;
  final equalPart = splitEqual(remainder, userIds);
  final result = <String, int>{
    for (final id in userIds) id: equalPart[id]! + (adjustmentMinor[id] ?? 0),
  };
  return result;
}

/// Combine several already-computed line-item splits (itemized mode) into a
/// single per-user total. Each map is the output of one of the functions above.
/// The combined result sums to the sum of the line totals.
Map<String, int> combineLineItems(Iterable<Map<String, int>> lineItemSplits) {
  final out = <String, int>{};
  for (final line in lineItemSplits) {
    line.forEach((id, amount) => out[id] = (out[id] ?? 0) + amount);
  }
  return out;
}

// ---------------------------------------------------------------------------
// internals
// ---------------------------------------------------------------------------

/// Allocate [totalMinor] across users given each user's *ideal* (possibly
/// fractional) share. Uses the largest-remainder (Hamilton) method: floor every
/// share, then hand out the leftover minor units to the users with the biggest
/// fractional parts (ties broken by id) so the result is deterministic and sums
/// exactly to [totalMinor].
Map<String, int> _largestRemainder(int totalMinor, Map<String, double> ideal) {
  final floors = <String, int>{};
  var allocated = 0;
  ideal.forEach((id, share) {
    final f = share.floor();
    floors[id] = f;
    allocated += f;
  });
  var remainder = totalMinor - allocated; // # of +1 minor units still to give

  final ids = ideal.keys.toList()
    ..sort((a, b) {
      final fa = ideal[a]! - ideal[a]!.floor();
      final fb = ideal[b]! - ideal[b]!.floor();
      final c = fb.compareTo(fa); // larger fractional part first
      return c != 0 ? c : a.compareTo(b);
    });

  var i = 0;
  while (remainder > 0 && ids.isNotEmpty) {
    final id = ids[i % ids.length];
    floors[id] = floors[id]! + 1;
    remainder--;
    i++;
  }
  // If remainder is negative (ideal shares summed above total due to caller
  // error), claw back from the smallest fractional parts for safety.
  var j = ids.length - 1;
  while (remainder < 0 && ids.isNotEmpty) {
    final id = ids[j % ids.length];
    floors[id] = floors[id]! - 1;
    remainder++;
    j--;
    if (j < 0) j = ids.length - 1;
  }
  return floors;
}

void _requireNonEmpty(Iterable<String> ids) {
  if (ids.isEmpty) {
    throw SplitException('at least one participant is required');
  }
}
