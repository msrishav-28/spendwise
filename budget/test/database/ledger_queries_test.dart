import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('FinanceDatabase ledger & reporting queries (F-034, F-046, F-048)', () {
    test('getAmountOfWallets counts wallets rather than budgets (F-048)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('w1'),
              name: 'Checking',
              order: 0,
            ),
          );
      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('w2'),
              name: 'Savings',
              order: 1,
            ),
          );
      // Add 3 budgets so wallet count (2) != budget count (3)
      for (int i = 0; i < 3; i++) {
        await db.into(db.budgets).insert(
              BudgetsCompanion.insert(
                budgetPk: Value('b$i'),
                name: 'Budget $i',
                amount: 100,
                startDate: DateTime(2026, 1, 1),
                endDate: DateTime(2026, 1, 31),
                periodLength: 1,
                reoccurrence: const Value(BudgetReoccurence.monthly),
                colour: const Value('ff0000'),
                order: i,
                walletFk: const Value('w1'),
                addedTransactionsOnly: const Value(false),
              ),
            );
      }

      expect(await db.getAmountOfWallets(), 2);
    });

    test('getTotalTowardsObjective uses objectiveFk for goals and objectiveLoanFk for loans (F-034)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Cash',
              currency: const Value('USD'),
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('c1'),
              name: 'Savings',
              order: 0,
            ),
          );
      await db.into(db.objectives).insert(
            ObjectivesCompanion.insert(
              objectivePk: const Value('goal_1'),
              name: 'Goal 1',
              amount: 1000.0,
              order: 0,
              walletFk: const Value('0'),
            ),
          );
      await db.into(db.objectives).insert(
            ObjectivesCompanion.insert(
              objectivePk: const Value('loan_1'),
              type: const Value(ObjectiveType.loan),
              name: 'Loan 1',
              amount: 200.0,
              order: 1,
              walletFk: const Value('0'),
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_goal'),
              name: 'Goal deposit',
              amount: 250.0,
              note: '',
              categoryFk: 'c1',
              walletFk: const Value('0'),
              paid: const Value(true),
              objectiveFk: const Value('goal_1'),
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_loan'),
              name: 'Loan payment',
              amount: -75.0,
              note: '',
              categoryFk: 'c1',
              walletFk: const Value('0'),
              paid: const Value(true),
              objectiveLoanFk: const Value('loan_1'),
            ),
          );

      final wallet = await (db.select(db.wallets)
            ..where((w) => w.walletPk.equals('0')))
          .getSingle();
      final allWallets = AllWallets(list: [wallet], indexedByPk: {'0': wallet});

      final double? goalTotal = await db.getTotalTowardsObjective(
        allWallets,
        'goal_1',
        ObjectiveType.goal,
      );
      final double? loanTotal = await db.getTotalTowardsObjective(
        allWallets,
        'loan_1',
        ObjectiveType.loan,
      );

      expect(goalTotal, 250.0);
      expect(loanTotal, -75.0);
    });

    test('watchTotalWithCountOfCreditDebtLongTermLoansOffset sums mixed income and expense loans accurately (F-034)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Cash',
              currency: const Value('USD'),
              order: 0,
            ),
          );
      // Borrowed (income: true => -100), Lent (income: false => +40) => net -60
      await db.into(db.objectives).insert(
            ObjectivesCompanion.insert(
              objectivePk: const Value('o1'),
              name: 'Borrowed',
              amount: 100.0,
              income: const Value(true),
              dateCreated: Value(DateTime(2026, 1, 1)),
              colour: const Value('ff0000'),
              order: 0,
              type: const Value(ObjectiveType.loan),
              walletFk: const Value('0'),
            ),
          );
      await db.into(db.objectives).insert(
            ObjectivesCompanion.insert(
              objectivePk: const Value('o2'),
              name: 'Lent',
              amount: 40.0,
              income: const Value(false),
              dateCreated: Value(DateTime(2026, 1, 2)),
              colour: const Value('00ff00'),
              order: 1,
              type: const Value(ObjectiveType.loan),
              walletFk: const Value('0'),
            ),
          );

      final wallet = await (db.select(db.wallets)
            ..where((w) => w.walletPk.equals('0')))
          .getSingle();
      final allWallets = AllWallets(list: [wallet], indexedByPk: {'0': wallet});

      final TotalWithCount? result = await db
          .watchTotalWithCountOfCreditDebtLongTermLoansOffset(
            allWallets: allWallets,
            isCredit: null,
            selectedTab: 1,
          )
          .first;

      expect(result?.total, closeTo(-60.0, 1e-9));
    });

    test('onlyShowIfNotExcludedFromBudget matches exact budget ID instead of substring "1" inside "10" (F-046)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Cash',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('c1'),
              name: 'Food',
              order: 0,
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_excl_10'),
              name: 'Excluded from 10 only',
              amount: -20.0,
              note: '',
              categoryFk: 'c1',
              walletFk: const Value('0'),
              budgetFksExclude: const Value(['10']),
            ),
          );

      final List<Transaction> visibleInBudget1 = await (db.select(db.transactions)
            ..where((t) => db.onlyShowIfNotExcludedFromBudget(t, '1')))
          .get();
      final List<Transaction> visibleInBudget10 =
          await (db.select(db.transactions)
                ..where((t) => db.onlyShowIfNotExcludedFromBudget(t, '10')))
              .get();

      expect(visibleInBudget1.map((t) => t.transactionPk), ['tx_excl_10']);
      expect(visibleInBudget10, isEmpty);
    });

    test('deleteCategoryBudgetLimits logs CategoryBudgetLimit delete type (F-029)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Cash',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('c1'),
              name: 'Food',
              order: 0,
            ),
          );
      await db.into(db.budgets).insert(
            BudgetsCompanion.insert(
              budgetPk: const Value('b1'),
              name: 'Monthly',
              amount: 500,
              startDate: DateTime(2026, 1, 1),
              endDate: DateTime(2026, 1, 31),
              periodLength: 1,
              order: 0,
            ),
          );
      await db.into(db.categoryBudgetLimits).insert(
            CategoryBudgetLimitsCompanion.insert(
              categoryLimitPk: const Value('cbl_1'),
              categoryFk: 'c1',
              budgetFk: 'b1',
              amount: 100,
            ),
          );

      await db.deleteCategoryBudgetLimitsInBudget('b1');
      final List<DeleteLog> logs = await db.select(db.deleteLogs).get();
      expect(logs.length, 1);
      expect(logs.single.type, DeleteLogType.CategoryBudgetLimit);
      expect(logs.single.entryPk, 'cbl_1');
    });

    test('deleteObjective clears both objectiveFk and objectiveLoanFk in one pass (F-033)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('0'),
              name: 'Cash',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('c1'),
              name: 'Misc',
              order: 0,
            ),
          );
      await db.into(db.objectives).insert(
            ObjectivesCompanion.insert(
              objectivePk: const Value('obj_1'),
              name: 'Target',
              amount: 100,
              order: 0,
              type: const Value(ObjectiveType.goal),
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_both'),
              name: 'Linked both',
              amount: -25,
              note: '',
              categoryFk: 'c1',
              walletFk: const Value('0'),
              objectiveFk: const Value('obj_1'),
              objectiveLoanFk: const Value('obj_1'),
            ),
          );

      final Objective obj = await (db.select(db.objectives)
            ..where((o) => o.objectivePk.equals('obj_1')))
          .getSingle();
      await db.deleteObjective(null, obj);

      final Transaction after = await db.getTransactionFromPk('tx_both');
      expect(after.objectiveFk, isNull);
      expect(after.objectiveLoanFk, isNull);
    });

    test('getAllTransactionsFromWallet with paidOnly: false includes unpaid transactions (F-033)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value('w_unpaid'),
              name: 'Upcoming',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('c1'),
              name: 'Bills',
              order: 0,
            ),
          );
      await db.into(db.transactions).insert(
            TransactionsCompanion.insert(
              transactionPk: const Value('tx_unpaid'),
              name: 'Future rent',
              amount: -1000,
              note: '',
              categoryFk: 'c1',
              walletFk: const Value('w_unpaid'),
              paid: const Value(false),
            ),
          );

      expect(await db.getAllTransactionsFromWallet('w_unpaid'), isEmpty);
      expect(
        (await db.getAllTransactionsFromWallet('w_unpaid', paidOnly: false))
            .map((t) => t.transactionPk),
        ['tx_unpaid'],
      );
    });

    test('deleteCategory creates delete logs for child subcategories cleanly (F-029, F-033)',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('cat_parent'),
              name: 'Food',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value('cat_child'),
              name: 'Coffee',
              order: 1,
              mainCategoryPk: const Value('cat_parent'),
            ),
          );

      await db.deleteCategory('cat_parent', 0);

      final List<DeleteLog> logs = await db.select(db.deleteLogs).get();
      final Set<String> deletedCategoryPks = logs
          .where((l) => l.type == DeleteLogType.TransactionCategory)
          .map((l) => l.entryPk)
          .toSet();
      expect(deletedCategoryPks, containsAll(['cat_parent', 'cat_child']));
    });
  });
}
