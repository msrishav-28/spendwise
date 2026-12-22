import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/budgetHistoryLineGraph.dart';
import 'package:budget/widgets/pieChart.dart';
import 'package:budget/widgets/selectAmount.dart';
import 'package:budget/widgets/util/watchForDayChange.dart';
import 'package:drift/drift.dart' hide isNull;
import 'package:drift/native.dart';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initWidgetSettings() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
}

void main() {
  group('Calculator & Chart NaN/RangeError/build-phase guards (F-041)', () {
    test('evaluateCalculatorExpression returns 0 on 0/0, 1/0, and invalid syntax',
        () {
      expect(evaluateCalculatorExpression('2+3*4'), 14.0);
      expect(evaluateCalculatorExpression('0/0'), 0.0);
      expect(evaluateCalculatorExpression('1/0'), 0.0);
      expect(evaluateCalculatorExpression(''), 0.0);
      expect(evaluateCalculatorExpression('+++'), 0.0);
    });

    testWidgets(
        'BudgetHistoryLineGraph handles < 3 spots without RangeError or sync setState during build',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      bool buildPhaseCallback = false;
      bool isInBuild = false;

      final TransactionWallet wallet = TransactionWallet(
        walletPk: '0',
        name: 'Primary',
        dateCreated: DateTime.utc(2026, 1, 1),
        order: 0,
        decimals: 2,
      );
      final AllWallets allWallets =
          AllWallets(list: <TransactionWallet>[wallet], indexedByPk: {'0': wallet});

      await tester.pumpWidget(
        Provider<AllWallets>.value(
          value: allWallets,
          child: MaterialApp(
            theme: getLightTheme(),
            home: Scaffold(
              body: Builder(
                builder: (BuildContext context) {
                  isInBuild = true;
                  final Widget chart = SizedBox(
                    height: 220,
                    child: BudgetHistoryLineGraph(
                      budget: Budget(
                        budgetPk: 'b1',
                        name: 'Monthly',
                        amount: 100.0,
                        startDate: DateTime.utc(2026, 1, 1),
                        endDate: DateTime.utc(2026, 1, 31),
                        periodLength: 1,
                        order: 0,
                        walletFk: '0',
                        dateCreated: DateTime.utc(2026, 1, 1),
                        income: false,
                        archived: false,
                        addedTransactionsOnly: false,
                        pinned: false,
                        isAbsoluteSpendingLimit: false,
                      ),
                      color: Colors.blue,
                      dateRanges: <DateTimeRange>[
                        DateTimeRange(
                          start: DateTime(2026, 1, 1),
                          end: DateTime(2026, 1, 31),
                        ),
                      ],
                      spots: const <List<FlSpot>>[
                        <FlSpot>[FlSpot(0, 0)],
                      ],
                      horizontalLineAt: 100,
                      extraCategorySpots: const <String, List<FlSpot>>{},
                      categoriesMapped: const <String, TransactionCategory>{},
                      loadAllEvenIfZero: false,
                      setNoPastRegionsAreZero: (bool _) {
                        if (isInBuild) {
                          buildPhaseCallback = true;
                        }
                      },
                    ),
                  );
                  isInBuild = false;
                  return chart;
                },
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(buildPhaseCallback, isFalse);
      expect(find.byType(BudgetHistoryLineGraph), findsOneWidget);
    });

    test('clampPieTouchIndex safely handles -1 and out-of-bounds indices', () {
      expect(clampPieTouchIndex(-1, 3), isNull);
      expect(clampPieTouchIndex(3, 3), isNull);
      expect(clampPieTouchIndex(1, 0), isNull);
      expect(clampPieTouchIndex(2, 3), 2);
    });
  });

  group('Budget limit toggle & WatchForDayChange lifecycle (F-035, F-049)', () {
    test(
        'toggleAbsolutePercentSpendingCategoryBudgetLimits avoids NaN/Infinity on zero budget or zero parent limit',
        () async {
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      final TransactionWallet wallet = TransactionWallet(
        walletPk: '0',
        name: 'Primary',
        currency: 'usd',
        dateCreated: DateTime.utc(2026, 1, 1),
        order: 0,
        decimals: 2,
      );
      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value<String>('0'),
              name: 'Primary',
              currency: const Value<String?>('usd'),
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value<String>('cat-main'),
              name: 'Food',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value<String>('cat-sub'),
              name: 'Coffee',
              order: 1,
              mainCategoryPk: const Value<String?>('cat-main'),
            ),
          );
      await db.into(db.budgets).insert(
            BudgetsCompanion.insert(
              budgetPk: const Value<String>('b1'),
              name: 'Zero Budget',
              amount: 0.0,
              startDate: DateTime.utc(2026, 1, 1),
              endDate: DateTime.utc(2026, 1, 31),
              periodLength: 1,
              order: 0,
              walletFk: const Value<String>('0'),
            ),
          );
      await db.into(db.categoryBudgetLimits).insert(
            CategoryBudgetLimitsCompanion.insert(
              categoryLimitPk: const Value<String>('l-main'),
              categoryFk: 'cat-main',
              budgetFk: 'b1',
              amount: 0.0,
              walletFk: const Value<String>('0'),
            ),
          );
      await db.into(db.categoryBudgetLimits).insert(
            CategoryBudgetLimitsCompanion.insert(
              categoryLimitPk: const Value<String>('l-sub'),
              categoryFk: 'cat-sub',
              budgetFk: 'b1',
              amount: 50.0,
              walletFk: const Value<String>('0'),
            ),
          );

      final AllWallets allWallets =
          AllWallets(list: <TransactionWallet>[wallet], indexedByPk: {'0': wallet});

      await db.toggleAbsolutePercentSpendingCategoryBudgetLimits(
        allWallets,
        'b1',
        0.0,
        true,
      );

      final List<CategoryBudgetLimit> limits =
          await db.select(db.categoryBudgetLimits).get();
      for (final CategoryBudgetLimit lim in limits) {
        expect(lim.amount.isFinite, isTrue);
      }
    });

    testWidgets('WatchForDayChange cancels its periodic timer cleanly on dispose',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      await tester.pumpWidget(
        const MaterialApp(
          home: WatchForDayChange(child: Text('DAY_WATCHER')),
        ),
      );
      expect(find.text('DAY_WATCHER'), findsOneWidget);

      // Unmount widget; if WatchForDayChange used uncancelled Future.delayed or
      // leaked Timer.periodic, flutter_test throws "A Timer is still pending".
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pump(const Duration(seconds: 2));
    });
  });
}
