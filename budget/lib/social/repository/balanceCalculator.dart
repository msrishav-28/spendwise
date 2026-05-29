/// Pure balance math for Spendwise groups/friends.
///
/// Computes per-user **net balances** from shared expenses + settlements, and
/// **simplifies debts** (minimises the number of transfers needed to settle a
/// group). All amounts are integer minor units (e.g. cents); single-currency
/// (callers compute one currency at a time — balances are never summed across
/// currencies, per docs/05_SPLITWISE_FEATURES.md). No Flutter / IO deps.
///
/// Mirrors the server-side `group_balances` view / `simplify_group_debts` RPC
/// (docs/04_SUPABASE_BACKEND.md); kept here for offline display + unit testing.
library;

/// A single settle-up transfer: [from] pays [to] [amountMinor].
class Transfer {
  final String from;
  final String to;
  final int amountMinor;
  const Transfer(this.from, this.to, this.amountMinor);

  @override
  bool operator ==(Object other) =>
      other is Transfer &&
      other.from == from &&
      other.to == to &&
      other.amountMinor == amountMinor;

  @override
  int get hashCode => Object.hash(from, to, amountMinor);

  @override
  String toString() => 'Transfer($from -> $to: $amountMinor)';
}

/// Net balance per user, in minor units. Positive = the user is **owed** money
/// (a creditor); negative = the user **owes** money (a debtor).
///
/// net = (paid) - (owed) + (settlements sent) - (settlements received)
///
/// Across a consistent set of expenses/settlements the values always sum to 0.
Map<String, int> computeNetBalances({
  required Map<String, int> paid,
  required Map<String, int> owed,
  Map<String, int> settlementsSent = const {},
  Map<String, int> settlementsReceived = const {},
}) {
  final users = <String>{
    ...paid.keys,
    ...owed.keys,
    ...settlementsSent.keys,
    ...settlementsReceived.keys,
  };
  final net = <String, int>{};
  for (final u in users) {
    net[u] = (paid[u] ?? 0) -
        (owed[u] ?? 0) +
        (settlementsSent[u] ?? 0) -
        (settlementsReceived[u] ?? 0);
  }
  return net;
}

/// Minimise the transfers needed to settle the given [netBalances] (which must
/// sum to ~0). Classic greedy min-cash-flow: repeatedly settle the largest
/// debtor against the largest creditor. Produces at most (n-1) transfers and
/// fully zeroes everyone. Deterministic (ties broken by user id).
List<Transfer> simplifyDebts(Map<String, int> netBalances) {
  // Mutable working copy, dropping already-settled (zero) entries.
  final balances = <String, int>{
    for (final e in netBalances.entries)
      if (e.value != 0) e.key: e.value,
  };
  final transfers = <Transfer>[];

  while (balances.isNotEmpty) {
    // Largest creditor (max positive) and largest debtor (min negative).
    String? creditor;
    String? debtor;
    var maxCredit = 0;
    var maxDebit = 0; // most negative
    // Iterate in id order so ties are deterministic.
    final ids = balances.keys.toList()..sort();
    for (final id in ids) {
      final b = balances[id]!;
      if (b > maxCredit) {
        maxCredit = b;
        creditor = id;
      }
      if (b < maxDebit) {
        maxDebit = b;
        debtor = id;
      }
    }
    if (creditor == null || debtor == null) break; // all zero (rounding safety)

    final amount = maxCredit < -maxDebit ? maxCredit : -maxDebit;
    transfers.add(Transfer(debtor, creditor, amount));

    balances[creditor] = balances[creditor]! - amount;
    balances[debtor] = balances[debtor]! + amount;
    if (balances[creditor] == 0) balances.remove(creditor);
    if (balances[debtor] == 0) balances.remove(debtor);
  }
  return transfers;
}
