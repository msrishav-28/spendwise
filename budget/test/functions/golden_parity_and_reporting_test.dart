import 'dart:async';

import 'package:budget/database/tables.dart';
import 'package:budget/functions/currency_math.dart';
import 'package:budget/pages/activityPage.dart';
import 'package:budget/pages/pastBudgetsPage.dart';
import 'package:budget/social/repository/balanceCalculator.dart';
import 'package:budget/social/repository/splitEngine.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/budgetContainer.dart';
import 'package:budget/widgets/lineGraph.dart';
import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  // spendwise-backend/tests/golden/golden_tests.json, kept local for CI.
  group('backend golden parity', () {
    for (final (code, exponent, decimal, minor) in const [
      ('JPY', 0, '1250', 1250),
      ('USD', 2, '12.34', 1234),
      ('EUR', 2, '-0.05', -5),
      ('KWD', 3, '1.007', 1007),
      ('BHD', 3, '9.5', 9500),
      ('JPY', 0, '3.1', null),
      ('USD', 2, '0.005', null),
      ('KWD', 3, '1.0001', null),
    ]) {
      test('$code $decimal', () {
        expect(CurrencyMath.exponentFor(code), exponent);
        expect(CurrencyMath.tryDecimalToMinor(decimal, code), minor);
      });
    }

    for (final (code, total, weights, owed) in const [
      ('USD', 100, [1, 1, 1], [34, 33, 33]),
      ('JPY', 2, [1, 1, 1], [1, 1, 0]),
      ('EUR', 101, [1, 2, 3], [17, 34, 50]),
      ('KWD', 1007, [5, 0, 3], [629, 0, 378]),
    ]) {
      test('$code largest remainder for $total', () {
        final split = splitShares(total, {
          for (final (i, weight) in weights.indexed) '$i': weight,
        });
        expect(split, {for (final (i, amount) in owed.indexed) '$i': amount});
      });
    }

    test('USD multi-payer with partial settlement', () {
      expect(
          computeNetBalances(
            paid: {'a': 700, 'b': 300},
            owed: {'a': 334, 'b': 333, 'c': 333},
            settlementsSent: {'c': 200},
            settlementsReceived: {'a': 200},
          ),
          {'a': 166, 'b': -33, 'c': -133});
    });

    test('opposing balances in distinct currencies never cancel', () {
      expect({
        'JPY': computeNetBalances(paid: {'a': 500}, owed: {'b': 500}),
        'BHD': computeNetBalances(paid: {'b': 500}, owed: {'a': 500}),
      }, {
        'JPY': {'a': 500, 'b': -500},
        'BHD': {'a': -500, 'b': 500},
      });
    });
  });

  setUp(() async {
    final oldSettings = appStateSettings;
    final oldCurrencies = currenciesJSON;
    addTearDown(() {
      appStateSettings = oldSettings;
      currenciesJSON = oldCurrencies;
    });
    SharedPreferences.setMockInitialValues({});
    sharedPreferences = await SharedPreferences.getInstance();
    appStateSettings = {
      'selectedWalletPk': '0',
      'currentUserEmail': 'me',
      'removeZeroTransactionEntries': false,
      'showTotalSpentForBudget': true,
      'cachedCurrencyExchange': {'usd': 1, 'eur': 0.9},
    };
    currenciesJSON = {
      'usd': {'Symbol': r'$'}
    };
  });

  test('invalid FX cannot become a one-to-one conversion', () {
    for (final rate in [0, -1, double.nan, double.infinity, 'bad', null]) {
      appStateSettings['cachedCurrencyExchange'] = {'eur': rate};
      expect(amountRatioFromToCurrency('usd', 'eur'), isNull);
      expect(() => getCurrencyExchangeRate('eur'),
          throwsA(isA<CurrencyMathException>()));
    }
    expect(amountRatioFromToCurrency('eur', 'EUR'), 1);
  });

  test('a corrupt override falls back only to a valid cached quote', () {
    appStateSettings['customCurrencyAmounts'] = {'eur': double.nan};
    expect(getCurrencyExchangeRate('EUR'), 0.9);
  });

  test('Supabase refresh only merges positive finite USD quotes', () async {
    final ok = await getExchangeRates(
        fetchSupabase: () async => [
              {
                'base_currency': 'USD',
                'quote_currency': 'JPY',
                'rate': '150.5'
              },
              {'base_currency': 'EUR', 'quote_currency': 'JPY', 'rate': 200},
              {'base_currency': 'USD', 'quote_currency': 'EUR', 'rate': 0},
              {
                'base_currency': 'USD',
                'quote_currency': 'GBP',
                'rate': double.infinity
              },
            ]);
    expect(ok, isTrue);
    expect(appStateSettings['cachedCurrencyExchange'],
        {'usd': 1, 'eur': 0.9, 'jpy': 150.5});
    expect(getCurrencyExchangeRate('JPY'), 150.5);
  });

  test('Supabase timeout falls back to validated CDN rates', () async {
    final ok = await http.runWithClient(
      () => getExchangeRates(
          fetchSupabase: () async => throw TimeoutException('timeout')),
      () => MockClient((_) async => http.Response(
          '{"usd":{"eur":0.92,"bad":-1,"jpy":"NaN","gbp":"Infinity"}}', 200)),
    );
    expect(ok, isTrue);
    expect(appStateSettings['cachedCurrencyExchange'], {'usd': 1, 'eur': 0.92});
  });

  test('unusable responses preserve the last known rates and report failure',
      () async {
    for (final response in [
      http.Response('{"usd":{"eur":0}}', 200),
      http.Response('not JSON', 200),
      http.Response('{}', 503)
    ]) {
      final ok = await http.runWithClient(
        () => getExchangeRates(fetchSupabase: () async => []),
        () => MockClient((_) async => response),
      );
      expect(ok, isFalse);
      expect(getCurrencyExchangeRate('eur'), 0.9);
    }
  });

  group('Drift cascades', () {
    late FinanceDatabase db;
    setUp(() async {
      db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      recentlyDeletedTransactions.clear();
      addTearDown(recentlyDeletedTransactions.clear);
      await db.customStatement('PRAGMA foreign_keys = ON');
      for (final id in ['0', '1']) {
        await db.into(db.wallets).insert(WalletsCompanion.insert(
            walletPk: Value(id), name: 'Wallet $id', order: int.parse(id)));
        await db.into(db.categories).insert(CategoriesCompanion.insert(
            categoryPk: Value('c$id'),
            name: 'Category $id',
            order: int.parse(id),
            dateTimeModified: Value(DateTime(2020))));
      }
    });

    test('missing FX prevents moving transactions at parity', () async {
      final source = (await db.getAllWallets())
          .firstWhere((w) => w.walletPk == '0')
          .copyWith(currency: const Value('usd'));
      final target =
          source.copyWith(walletPk: '1', currency: const Value('jpy'));
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          categoryFk: 'c0', amount: -5, note: '', name: 'Purchase'));
      final wallets = AllWallets(
          list: [source, target], indexedByPk: {'0': source, '1': target});
      await expectLater(db.moveWalletTransactions(wallets, '0', '1'),
          throwsA(isA<CurrencyMathException>()));
      expect((await db.select(db.transactions).getSingle()).walletFk, '0');
    });

    test('same title keeps its highest-order entry in each category', () async {
      for (final id in ['c0', 'c1']) {
        for (final order in [1, 2]) {
          await db.into(db.associatedTitles).insert(
              AssociatedTitlesCompanion.insert(
                  associatedTitlePk: Value('$id-$order'),
                  categoryFk: id,
                  title: 'Market',
                  order: order));
        }
      }
      await db.fixDuplicateAssociatedTitles();
      await db.fixDuplicateAssociatedTitles();
      expect(
          (await db.select(db.associatedTitles).get())
              .map((t) => t.associatedTitlePk),
          unorderedEquals(['c0-2', 'c1-2']));
    });

    test('failed wallet delete rolls back remapping, order and logs', () async {
      appStateSettings['selectedWalletPk'] = '1';
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          categoryFk: 'c1',
          walletFk: const Value('1'),
          amount: -5,
          note: '',
          name: 'Rent'));
      await db.into(db.objectives).insert(ObjectivesCompanion.insert(
          name: 'Goal', amount: 10, order: 0, walletFk: const Value('1')));
      await db.customStatement("CREATE TRIGGER fail BEFORE DELETE ON wallets "
          "BEGIN SELECT RAISE(ABORT, 'blocked'); END");
      await expectLater(db.deleteWallet('1', 1), throwsA(containsBlocked));
      expect(appStateSettings['selectedWalletPk'], '1');
      expect(recentlyDeletedTransactions, isEmpty);
      expect((await db.select(db.transactions).getSingle()).walletFk, '1');
      expect((await db.select(db.objectives).getSingle()).walletFk, '1');
      expect((await db.getAllWallets()).map((w) => w.order),
          unorderedEquals([0, 1]));
      expect(await db.getAllDeleteLogs(), isEmpty);
    });

    test(
        'primary wallet promotion retains unpaid entries and detaches deleted pairs',
        () async {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: const Value('out'),
          categoryFk: 'c0',
          amount: -5,
          note: '',
          name: 'From'));
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: const Value('in'),
          pairedTransactionFk: const Value('out'),
          categoryFk: 'c1',
          walletFk: const Value('1'),
          amount: 5,
          note: '',
          name: 'To'));
      await db.deleteWallet('0', 0);
      final remaining = await db.select(db.transactions).getSingle();
      expect(remaining.transactionPk, 'in');
      expect(remaining.walletFk, '0');
      expect(remaining.pairedTransactionFk, isNull);
      expect((await db.select(db.wallets).getSingle()).name, 'Wallet 1');
      expect(recentlyDeletedTransactions.map((t) => t.key), ['out']);
      expect(recentlyDeletedTransactions.single.value.pairedTransactionFk,
          isNull);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    });

    test('cascade delete strips stale pairedTransactionFk from undo snapshot',
        () async {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: const Value('p-out'),
          categoryFk: 'c0',
          walletFk: const Value('0'),
          amount: -10,
          note: '',
          name: 'Out'));
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: const Value('p-in'),
          pairedTransactionFk: const Value('p-out'),
          categoryFk: 'c1',
          walletFk: const Value('1'),
          amount: 10,
          note: '',
          name: 'In'));
      await db.deleteWallet('1', 1);
      expect(recentlyDeletedTransactions.single.key, 'p-in');
      expect(recentlyDeletedTransactions.single.value.pairedTransactionFk,
          isNull);
      // Re-inserting detached undo entry must succeed with foreign_keys = ON
      // even after deleting 'p-out'.
      await db.deleteCategory('c0', 0);
      await db.into(db.categories).insert(CategoriesCompanion.insert(
          categoryPk: const Value('c1-restore'),
          name: 'Restore',
          order: 0,
          dateTimeModified: Value(DateTime(2020))));
      final restored = recentlyDeletedTransactions.first.value
          .copyWith(categoryFk: 'c1-restore', walletFk: '0');
      await db.into(db.transactions).insert(restored);
      expect(await db.customSelect('PRAGMA foreign_key_check').get(), isEmpty);
    });

    test('failed createDeleteLogs does not leave phantom undo entries',
        () async {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          transactionPk: const Value('tx-del'),
          categoryFk: 'c0',
          amount: -5,
          note: '',
          name: 'Item'));
      await db.customStatement(
          "CREATE TRIGGER fail_log BEFORE INSERT ON delete_logs "
          "BEGIN SELECT RAISE(ABORT, 'blocked'); END");
      await expectLater(
          db.createDeleteLogs(DeleteLogType.Transaction, ['tx-del']),
          throwsA(containsBlocked));
      expect(recentlyDeletedTransactions, isEmpty);
    });

    test('failed transaction insert rolls back category changes', () async {
      final before = await db.getCategoryInstance('c0');
      await db
          .customStatement("CREATE TRIGGER fail BEFORE INSERT ON transactions "
              "BEGIN SELECT RAISE(ABORT, 'blocked'); END");
      final tx = Transaction(
          transactionPk: 't',
          name: 'Purchase',
          amount: -5,
          categoryFk: 'c0',
          walletFk: '0',
          note: '',
          dateCreated: DateTime(2026),
          income: false,
          paid: true,
          skipPaid: false);
      await expectLater(db.createOrUpdateTransaction(tx, insert: true),
          throwsA(containsBlocked));
      expect(await db.getCategoryInstance('c0'), before);
      expect(await db.select(db.transactions).get(), isEmpty);
    });

    test('failed category delete restores titles and logs', () async {
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          categoryFk: 'c0', amount: -5, note: '', name: 'Purchase'));
      await db.into(db.associatedTitles).insert(
          AssociatedTitlesCompanion.insert(
              categoryFk: 'c0', title: 'Market', order: 0));
      await db
          .customStatement("CREATE TRIGGER fail BEFORE DELETE ON categories "
              "BEGIN SELECT RAISE(ABORT, 'blocked'); END");
      await expectLater(db.deleteCategory('c0', 0), throwsA(containsBlocked));
      expect(recentlyDeletedTransactions, isEmpty);
      expect(
          (await db.select(db.associatedTitles).getSingle()).title, 'Market');
      expect(await db.getAllDeleteLogs(), isEmpty);
    });

    test('failed objective delete restores transaction links and logs',
        () async {
      await db.into(db.objectives).insert(ObjectivesCompanion.insert(
          objectivePk: const Value('o'), name: 'Goal', amount: 10, order: 0));
      await db.into(db.transactions).insert(TransactionsCompanion.insert(
          categoryFk: 'c0',
          amount: -5,
          note: '',
          name: 'Purchase',
          objectiveFk: const Value('o')));
      await db
          .customStatement("CREATE TRIGGER fail BEFORE DELETE ON objectives "
              "BEGIN SELECT RAISE(ABORT, 'blocked'); END");
      final objective = await db.select(db.objectives).getSingle();
      await expectLater(
          db.deleteObjective(null, objective), throwsA(containsBlocked));
      expect((await db.select(db.transactions).getSingle()).objectiveFk, 'o');
      expect(await db.getAllDeleteLogs(), isEmpty);
    });
  });

  final wallet = TransactionWallet(
      walletPk: '0',
      name: 'Cash',
      dateCreated: DateTime(2026),
      order: 0,
      currency: 'usd',
      decimals: 2);
  final wallets = AllWallets(list: [wallet], indexedByPk: {'0': wallet});
  final budget = Budget(
      budgetPk: 'b',
      name: 'Food',
      amount: 100,
      startDate: DateTime(2026),
      endDate: DateTime(2026),
      income: false,
      archived: false,
      addedTransactionsOnly: false,
      periodLength: 1,
      dateCreated: DateTime(2026),
      pinned: false,
      order: 0,
      walletFk: '0',
      isAbsoluteSpendingLimit: false);

  Widget host(Widget child) => Provider<AllWallets>.value(
      value: wallets, child: MaterialApp(home: Scaffold(body: child)));

  testWidgets('budget progress can be removed before animation starts',
      (tester) async {
    await tester.pumpWidget(host(const AnimatedProgress(
        percent: 30, large: false, color: Colors.blue, getPercentText: null)));
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  test('graph reserves extra width only for multi-character symbols', () {
    expect(measureCurrencyStringExtraWidth(wallets), 0);
    currenciesJSON['usd']['Symbol'] = r'US$';
    expect(measureCurrencyStringExtraWidth(wallets), 15);
  });

  testWidgets('chart accepts touches with null or empty spots', (tester) async {
    await tester.pumpWidget(host(LineChartWrapper(points: [
      [Pair(0, 1), Pair(1, 2)]
    ])));
    final chart = tester.widget<LineChart>(find.byType(LineChart));
    final touch = chart.data.lineTouchData.touchCallback!;
    final event = FlTapDownEvent(TapDownDetails());
    touch(event, const LineTouchResponse([]));
    touch(event, const LineTouchResponse(null));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('member breakdown hides only the current-user-only filter',
      (tester) async {
    Widget summary(List<String> filters) => host(BudgetSpenderSummary(
          budget: budget.copyWith(memberTransactionFilters: Value(filters)),
          budgetRange:
              DateTimeRange(start: budget.startDate, end: budget.endDate),
          setSelectedMember: (_) {},
        ));
    await tester.pumpWidget(summary(['me']));
    await tester.pump(Duration.zero);
    final breakdown = find.byType(StreamBuilder<List<double?>>);
    expect(breakdown, findsNothing);
    await tester.pumpWidget(summary(['me', 'another']));
    expect(breakdown, findsOneWidget);
  });

  test('watched categories honor empty, inclusive and exclusive filters', () {
    const watched = [1, '10', '2'];
    List<String> selected(List<String>? include, List<String>? exclude) =>
        getSelectedCategoryFksConsideringBudget(
            budget.copyWith(
                categoryFks: Value(include),
                categoryFksExclude: Value(exclude)),
            watched);
    expect(selected(null, null), ['1', '10', '2']);
    expect(selected([], ['10']), ['1', '2']);
    expect(selected(['1', '10'], ['1']), ['10']);
    expect(getSelectedCategoryFksConsideringBudget(budget, []), isEmpty);
  });

  Widget dailySummary(double total, int days) => host(Builder(
      builder: (context) => Text(getAmountPerDayString(context,
          totalAmount: total,
          budgetAmount: 100,
          budget: budget,
          remainingDays: days))));

  testWidgets('daily allowance clamps zero and negative days to one',
      (tester) async {
    for (final days in [-1, 0, 1]) {
      await tester.pumpWidget(dailySummary(70, days));
      expect(find.textContaining(r'$30/'), findsOneWidget);
      expect(find.textContaining(' 1 '), findsOneWidget);
    }
  });

  testWidgets(
      'over-budget summary pairs the total and excess with the correct labels',
      (tester) async {
    await tester.pumpWidget(dailySummary(125, 1));
    expect(find.textContaining(r'$125 / $100'), findsOneWidget);
    appStateSettings['showTotalSpentForBudget'] = false;
    await tester.pumpWidget(dailySummary(125, 1));
    expect(find.textContaining(r'$25 over $100'), findsOneWidget);
  });
}

final containsBlocked =
    predicate<Object>((error) => error.toString().contains('blocked'));
