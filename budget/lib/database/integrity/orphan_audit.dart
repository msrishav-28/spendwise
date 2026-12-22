import 'package:budget/database/tables.dart';

/// Result of a non-destructive scan for ledger records missing parent categories.
class OrphanAuditResult {
  const OrphanAuditResult({
    required this.orphanedTransactionPks,
  });

  final List<String> orphanedTransactionPks;

  bool get hasOrphans => orphanedTransactionPks.isNotEmpty;
}

/// Non-destructive integrity checks for local Drift tables (`F-026`).
class OrphanAudit {
  /// Returns transactions whose [Transactions.categoryFk] does not match any
  /// existing main category OR subcategory, without deleting any rows.
  static Future<OrphanAuditResult> findOrphanedTransactions(
    FinanceDatabase db,
  ) async {
    final List<TransactionCategory> allCategories =
        await db.getAllCategories(includeSubCategories: true);
    final List<String> categoryPks = allCategories
        .map((TransactionCategory category) => category.categoryPk)
        .toList();

    final List<Transaction> wandering = await (db.select(db.transactions)
          ..where((t) => t.categoryFk.isNotIn(categoryPks)))
        .get();

    return OrphanAuditResult(
      orphanedTransactionPks:
          wandering.map((Transaction t) => t.transactionPk).toList(),
    );
  }
}
