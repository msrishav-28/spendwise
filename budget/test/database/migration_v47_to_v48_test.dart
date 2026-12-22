import 'dart:io';

import 'package:budget/database/schema_versions.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _LegacyV47Database extends GeneratedDatabase {
  _LegacyV47Database(super.e);

  @override
  int get schemaVersion => 47;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          final Schema47 v47 = Schema47(database: this);
          for (final DatabaseSchemaEntity entity in v47.entities) {
            if (entity is TableInfo<Table, Object?>) {
              await m.createTable(entity);
            }
          }
        },
      );
}

void main() {
  group('Drift v47 -> v48 migration, indexes & FK enforcement (F-038)', () {
    test(
        'upgrades populated v47 DB: deduplicates category_budget_limits, repairs orphans, adds indexes & enables PRAGMA foreign_keys',
        () async {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('spendwise_v47_v48_test_');
      final File dbFile = File('${tempDir.path}/legacy_v47.sqlite');
      _LegacyV47Database? v47Db;
      FinanceDatabase? upgradedDb;
      try {
        v47Db = _LegacyV47Database(NativeDatabase(dbFile));
        const int olderEpoch = 1700000000;
        const int newerEpoch = 1700001000;

        await v47Db.customInsert(
          'INSERT INTO wallets (wallet_pk, name, date_created, "order", decimals) VALUES (?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('0'),
            Variable.withString('Primary'),
            Variable.withInt(olderEpoch),
            Variable.withInt(0),
            Variable.withInt(2),
          ],
        );
        await v47Db.customInsert(
          'INSERT INTO categories (category_pk, name, date_created, "order", income) VALUES (?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('cat-food'),
            Variable.withString('Food'),
            Variable.withInt(olderEpoch),
            Variable.withInt(0),
            Variable.withInt(0),
          ],
        );
        await v47Db.customInsert(
          'INSERT INTO budgets (budget_pk, name, amount, start_date, end_date, period_length, date_created, "order", wallet_fk) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('b-monthly'),
            Variable.withString('Monthly'),
            Variable.withReal(500.0),
            Variable.withInt(olderEpoch),
            Variable.withInt(newerEpoch),
            Variable.withInt(1),
            Variable.withInt(olderEpoch),
            Variable.withInt(0),
            Variable.withString('0'),
          ],
        );
        // Duplicate (budget_fk, category_fk) rows in v47: older 100.0 and newer 250.0.
        await v47Db.customInsert(
          'INSERT INTO category_budget_limits (category_limit_pk, category_fk, budget_fk, amount, date_time_modified, wallet_fk) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('cbl-old'),
            Variable.withString('cat-food'),
            Variable.withString('b-monthly'),
            Variable.withReal(100.0),
            Variable.withInt(olderEpoch),
            Variable.withString('0'),
          ],
        );
        await v47Db.customInsert(
          'INSERT INTO category_budget_limits (category_limit_pk, category_fk, budget_fk, amount, date_time_modified, wallet_fk) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('cbl-new'),
            Variable.withString('cat-food'),
            Variable.withString('b-monthly'),
            Variable.withReal(250.0),
            Variable.withInt(newerEpoch),
            Variable.withString('0'),
          ],
        );
        // Orphaned category_budget_limit pointing to missing budget.
        await v47Db.customInsert(
          'INSERT INTO category_budget_limits (category_limit_pk, category_fk, budget_fk, amount, date_time_modified, wallet_fk) '
          'VALUES (?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('cbl-orphan'),
            Variable.withString('cat-food'),
            Variable.withString('missing-budget'),
            Variable.withReal(75.0),
            Variable.withInt(olderEpoch),
            Variable.withString('0'),
          ],
        );
        // Transaction with dangling nullable FKs (sub_category_fk, objective_fk, paired_transaction_fk).
        await v47Db.customInsert(
          'INSERT INTO transactions (transaction_pk, name, amount, note, category_fk, sub_category_fk, wallet_fk, date_created, income, paid, objective_fk, paired_transaction_fk) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('tx-1'),
            Variable.withString('Lunch'),
            Variable.withReal(-15.0),
            Variable.withString(''),
            Variable.withString('cat-food'),
            Variable.withString('missing-subcat'),
            Variable.withString('0'),
            Variable.withInt(newerEpoch),
            Variable.withInt(0),
            Variable.withInt(1),
            Variable.withString('missing-obj'),
            Variable.withString('missing-pair'),
          ],
        );

        await v47Db.close();
        v47Db = null;

        upgradedDb = FinanceDatabase(NativeDatabase(dbFile));
        expect(upgradedDb.schemaVersion, greaterThanOrEqualTo(48));

        // 1. PRAGMA foreign_keys must be enabled.
        final QueryRow fkRow =
            await upgradedDb.customSelect('PRAGMA foreign_keys').getSingle();
        expect(fkRow.data.values.first, 1);

        // 2. Duplicate + orphaned category_budget_limits cleaned, newest kept.
        final List<CategoryBudgetLimit> limits =
            await upgradedDb.select(upgradedDb.categoryBudgetLimits).get();
        expect(limits, hasLength(1));
        expect(limits.single.categoryLimitPk, 'cbl-new');
        expect(limits.single.amount, 250.0);

        // 3. Dangling nullable FKs cleared cleanly.
        final Transaction tx =
            await (upgradedDb.select(upgradedDb.transactions)
                  ..where((t) => t.transactionPk.equals('tx-1')))
                .getSingle();
        expect(tx.subCategoryFk, isNull);
        expect(tx.objectiveFk, isNull);
        expect(tx.pairedTransactionFk, isNull);

        // 4. Secondary indexes and unique index exist.
        final List<QueryRow> indexRows = await upgradedDb
            .customSelect(
              "SELECT name FROM sqlite_master WHERE type = 'index'",
            )
            .get();
        final Set<String> indexNames =
            indexRows.map((QueryRow r) => r.read<String>('name')).toSet();
        expect(
          indexNames,
          containsAll(<String>[
            'idx_transactions_wallet_date',
            'idx_transactions_category',
            'idx_transactions_paid_date',
            'idx_transactions_shared_budget',
            'idx_transactions_modified',
            'idx_cbl_budget_category_unique',
          ]),
        );

        // 5. Inserting duplicate (budget_fk, category_fk) fails at SQLite level.
        await expectLater(
          () => upgradedDb!.customInsert(
            'INSERT INTO category_budget_limits (category_limit_pk, category_fk, budget_fk, amount, wallet_fk) '
            'VALUES (?, ?, ?, ?, ?)',
            variables: <Variable<Object>>[
              Variable.withString('cbl-dup'),
              Variable.withString('cat-food'),
              Variable.withString('b-monthly'),
              Variable.withReal(300.0),
              Variable.withString('0'),
            ],
          ),
          throwsA(anything),
        );

        // 6. Inserting dangling FK fails under PRAGMA foreign_keys = ON.
        await expectLater(
          () => upgradedDb!.customInsert(
            'INSERT INTO transactions (transaction_pk, name, amount, note, category_fk, wallet_fk, date_created, income, paid) '
            'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
            variables: <Variable<Object>>[
              Variable.withString('tx-bad-fk'),
              Variable.withString('Bad'),
              Variable.withReal(-5.0),
              Variable.withString(''),
              Variable.withString('nonexistent-category'),
              Variable.withString('0'),
              Variable.withInt(newerEpoch),
              Variable.withInt(0),
              Variable.withInt(1),
            ],
          ),
          throwsA(anything),
        );
      } finally {
        await v47Db?.close();
        await upgradedDb?.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });

    test(
        'deleteCategory & deleteWallet succeed cleanly with PRAGMA foreign_keys = ON',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value<String>('0'),
              name: 'Primary',
              order: 0,
            ),
          );
      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value<String>('w-alt'),
              name: 'Alt',
              order: 1,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value<String>('cat-parent'),
              name: 'Parent',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value<String>('cat-child'),
              name: 'Child',
              order: 1,
              mainCategoryPk: const Value<String?>('cat-parent'),
            ),
          );
      await db.into(db.budgets).insert(
            BudgetsCompanion.insert(
              budgetPk: const Value<String>('b-alt'),
              name: 'Alt Budget',
              amount: 100.0,
              startDate: DateTime.utc(2025, 1, 1),
              endDate: DateTime.utc(2025, 2, 1),
              periodLength: 1,
              order: 0,
              walletFk: const Value<String>('w-alt'),
            ),
          );
      await db.into(db.objectives).insert(
            ObjectivesCompanion.insert(
              objectivePk: const Value<String>('obj-alt'),
              name: 'Alt Goal',
              amount: 500.0,
              order: 0,
              walletFk: const Value<String>('w-alt'),
            ),
          );
      await db.createOrUpdateCategoryLimit(
        const CategoryBudgetLimit(
          categoryLimitPk: 'lim-1',
          categoryFk: 'cat-child',
          budgetFk: 'b-alt',
          amount: 40.0,
          walletFk: 'w-alt',
        ),
        insert: false,
      );
      // Upsert same (budgetFk, categoryFk) cleanly without unique constraint error.
      await db.createOrUpdateCategoryLimit(
        const CategoryBudgetLimit(
          categoryLimitPk: 'lim-new-id',
          categoryFk: 'cat-child',
          budgetFk: 'b-alt',
          amount: 60.0,
          walletFk: 'w-alt',
        ),
        insert: false,
      );
      final List<CategoryBudgetLimit> allLimits =
          await db.select(db.categoryBudgetLimits).get();
      expect(allLimits, hasLength(1));
      expect(allLimits.single.amount, 60.0);

      await db.deleteCategory('cat-parent', 0);
      expect(await db.select(db.categories).get(), isEmpty);

      await db.deleteWallet('w-alt', 1);
      final List<TransactionWallet> remainingWallets =
          await db.select(db.wallets).get();
      expect(remainingWallets.map((w) => w.walletPk), <String>['0']);
      final Budget remappedBudget =
          await (db.select(db.budgets)
                ..where((b) => b.budgetPk.equals('b-alt')))
              .getSingle();
      expect(remappedBudget.walletFk, '0');
    });
  });
}
