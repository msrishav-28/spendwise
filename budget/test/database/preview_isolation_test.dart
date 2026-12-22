import 'package:budget/database/integrity/preview_isolation.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('PreviewDatabaseSession isolation (F-027)', () {
    test('does not overwrite live wallets, transactions, or DeleteLogs',
        () async {
      final FinanceDatabase liveDb = FinanceDatabase(NativeDatabase.memory());
      addTearDown(() async {
        // Closed explicitly if still open after session exit.
        await liveDb.close();
      });

      await liveDb.into(liveDb.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'My Real Checking',
              order: 0,
            ),
          );
      await liveDb.into(liveDb.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('cat_real'),
              name: 'Real Salary',
              order: 0,
            ),
          );
      await liveDb.into(liveDb.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('real_tx_1'),
              name: 'Paycheck',
              amount: 2500.0,
              note: '',
              categoryFk: 'cat_real',
              walletFk: const Value('0'),
            ),
          );
      await liveDb.into(liveDb.deleteLogs).insert(
            DeleteLogsCompanion.insert(
              deleteLogPk: const Value('del_1'),
              entryPk: 'old_entry',
              type: DeleteLogType.Transaction,
            ),
          );

      final PreviewDatabaseSession session =
          PreviewDatabaseSession.enter(liveDatabase: liveDb);

      expect(identical(session.previewDatabase, liveDb), isFalse);

      // Mutate wallets "0", "10", "11" and deleteLogs inside preview DB only.
      await session.previewDatabase.into(session.previewDatabase.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Bank',
              order: 0,
            ),
          );
      await session.previewDatabase.into(session.previewDatabase.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('11'),
              name: 'Bitcoin',
              order: 1,
            ),
          );
      await session.previewDatabase.deleteAllDeleteLogs();

      final FinanceDatabase restored = await session.exit();
      expect(identical(restored, liveDb), isTrue);

      final List<TransactionWallet> liveWallets =
          await liveDb.select(liveDb.wallets).get();
      expect(liveWallets.map((TransactionWallet w) => w.walletPk).toList(),
          <String>['0']);
      expect(liveWallets.single.name, 'My Real Checking');

      final List<Transaction> liveTxs =
          await liveDb.select(liveDb.transactions).get();
      expect(liveTxs.map((Transaction t) => t.transactionPk).toList(),
          <String>['real_tx_1']);

      final List<DeleteLog> liveDeletes =
          await liveDb.select(liveDb.deleteLogs).get();
      expect(liveDeletes.map((DeleteLog d) => d.deleteLogPk).toList(),
          <String>['del_1']);
    });
  });
}
