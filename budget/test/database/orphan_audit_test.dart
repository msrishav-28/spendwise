import 'package:budget/database/integrity/orphan_audit.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('OrphanAudit (F-026)', () {
    test(
        'flags missing categories non-destructively without deleting valid subcategory transactions',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Checking',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('cat_main'),
              name: 'Food',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('cat_sub'),
              name: 'Coffee',
              order: 1,
              mainCategoryPk: const Value('cat_main'),
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_sub'),
              name: 'Latte',
              amount: -4.50,
              note: '',
              categoryFk: 'cat_sub',
              walletFk: const Value('0'),
            ),
          );
      // Simulate a pre-FK/imported corrupted database row with FK checks temporarily off.
      await db.customStatement('PRAGMA foreign_keys = OFF');
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_orphan'),
              name: 'Lost Category',
              amount: -10.00,
              note: '',
              categoryFk: 'missing_category_fk',
              walletFk: const Value('0'),
            ),
          );
      await db.customStatement('PRAGMA foreign_keys = ON');

      final OrphanAuditResult result =
          await OrphanAudit.findOrphanedTransactions(db);

      expect(result.orphanedTransactionPks, <String>['tx_orphan']);
      expect(result.orphanedTransactionPks, isNot(contains('tx_sub')));

      // Non-destructive: both rows remain untouched in storage.
      final List<Transaction> allRows = await db.select(db.transactions).get();
      expect(allRows.map((Transaction t) => t.transactionPk).toSet(),
          <String>{'tx_sub', 'tx_orphan'});
    });
  });
}
