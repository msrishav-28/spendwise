import 'dart:io';

import 'package:budget/database/schema_versions.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

class _LegacyV46Database extends GeneratedDatabase {
  _LegacyV46Database(super.e);

  @override
  int get schemaVersion => 46;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {
          final Schema46 v46 = Schema46(database: this);
          for (final DatabaseSchemaEntity entity in v46.entities) {
            if (entity is TableInfo<Table, Object?>) {
              await m.createTable(entity);
            }
          }
        },
      );
}

void main() {
  group('Drift v46 -> v47 migration (F-024)', () {
    test('upgrades a populated v46 SQLite file to v47 preserving rows',
        () async {
      final Directory tempDir =
          await Directory.systemTemp.createTemp('spendwise_v46_test_');
      final File dbFile = File('${tempDir.path}/legacy_v46.sqlite');
      _LegacyV46Database? v46Db;
      FinanceDatabase? upgradedDb;
      try {
        v46Db = _LegacyV46Database(NativeDatabase(dbFile));
        final int nowEpoch = DateTime.now().millisecondsSinceEpoch ~/ 1000;
        await v46Db.customInsert(
          'INSERT INTO wallets (wallet_pk, name, date_created, "order", decimals) '
          'VALUES (?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('w1'),
            Variable.withString('Main Wallet'),
            Variable.withInt(nowEpoch),
            Variable.withInt(0),
            Variable.withInt(2),
          ],
        );
        await v46Db.customInsert(
          'INSERT INTO categories (category_pk, name, date_created, "order", income) '
          'VALUES (?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('c1'),
            Variable.withString('Groceries'),
            Variable.withInt(nowEpoch),
            Variable.withInt(0),
            Variable.withInt(0),
          ],
        );
        await v46Db.customInsert(
          'INSERT INTO transactions (transaction_pk, name, amount, note, category_fk, wallet_fk, date_created, income, paid) '
          'VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)',
          variables: <Variable<Object>>[
            Variable.withString('tx1'),
            Variable.withString('Apples'),
            Variable.withReal(-12.50),
            Variable.withString('market'),
            Variable.withString('c1'),
            Variable.withString('w1'),
            Variable.withInt(nowEpoch),
            Variable.withInt(0),
            Variable.withInt(1),
          ],
        );
        await v46Db.close();
        v46Db = null;

        upgradedDb = FinanceDatabase(NativeDatabase(dbFile));
        final List<Transaction> rows =
            await upgradedDb.select(upgradedDb.transactions).get();
        expect(rows, hasLength(1));
        expect(rows.single.transactionPk, 'tx1');
        expect(rows.single.name, 'Apples');
        expect(rows.single.sharedExpenseId, isNull);
      } finally {
        await v46Db?.close();
        await upgradedDb?.close();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    });
  });

  group('Drift intEnum ordinal freeze (R-026)', () {
    test('preserves all stored intEnum indices across releases', () {
      expect(
        BudgetReoccurence.values.map((e) => e.index).toList(),
        <int>[0, 1, 2, 3, 4],
      );
      expect(
        BudgetReoccurence.values.map((e) => e.name).toList(),
        <String>['custom', 'daily', 'weekly', 'monthly', 'yearly'],
      );
      expect(
        TransactionSpecialType.values.map((e) => e.name).toList(),
        <String>['upcoming', 'subscription', 'repetitive', 'credit', 'debt'],
      );
      expect(
        ObjectiveType.values.map((e) => e.name).toList(),
        <String>['goal', 'loan'],
      );
      expect(
        PaidStatus.values.map((e) => e.name).toList(),
        <String>['paid', 'notPaid', 'skipped'],
      );
      expect(
        MethodAdded.values.map((e) => e.name).toList(),
        <String>['email', 'shared', 'csv', 'preview', 'appLink'],
      );
      expect(
        SharedStatus.values.map((e) => e.name).toList(),
        <String>['waiting', 'shared', 'error'],
      );
      expect(
        DeleteLogType.values.map((e) => e.name).toList(),
        <String>[
          'TransactionWallet',
          'TransactionCategory',
          'Budget',
          'CategoryBudgetLimit',
          'Transaction',
          'TransactionAssociatedTitle',
          'ScannerTemplate',
          'Objective',
          'Unused',
        ],
      );
      expect(
        UpdateLogType.values.map((e) => e.name).toList(),
        <String>[
          'TransactionWallet',
          'TransactionCategory',
          'Budget',
          'CategoryBudgetLimit',
          'Transaction',
          'TransactionAssociatedTitle',
          'ScannerTemplate',
          'Objective',
          'Unused',
        ],
      );
    });
  });
}
