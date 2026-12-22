import 'package:budget/colors.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/initializeBiometrics.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initTestSettings({required bool requireAuth}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
  appStateSettings['requireAuth'] = requireAuth;
  appStateSettings['hasOnboarded'] = true;
}

void main() {
  group('InitializeBiometrics lifecycle re-lock (F-039)', () {
    testWidgets(
        're-locks on AppLifecycleState.resumed after pause and ignores transient inactive',
        (WidgetTester tester) async {
      await _initTestSettings(requireAuth: true);
      int calls = 0;
      AuthResult nextResult = AuthResult.authenticated;

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: InitializeBiometrics(
            biometricChecker: () async {
              calls++;
              return nextResult;
            },
            child: const Text('UNLOCKED_LEDGER'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(calls, 1);
      expect(find.text('UNLOCKED_LEDGER'), findsOneWidget);

      // Transient inactive (without paused/hidden) must NOT re-lock.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(calls, 1);
      expect(find.text('UNLOCKED_LEDGER'), findsOneWidget);

      // Backgrounding (paused -> resumed) MUST immediately re-lock and re-prompt.
      nextResult = AuthResult.unauthenticated;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      // Lock screen renders BreathingWidget (continuous animation), so advance frames cleanly.
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));

      expect(calls, 2);
      expect(find.text('UNLOCKED_LEDGER'), findsNothing);
      expect(find.byIcon(Icons.lock), findsOneWidget);
    });
  });

  group('Deep link /addTransaction confirmation gate (F-039)', () {
    testWidgets(
        'does not write transaction unless explicit confirmation returns true',
        (WidgetTester tester) async {
      await _initTestSettings(requireAuth: false);
      final FinanceDatabase db = FinanceDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      await db.into(db.wallets).insert(
            WalletsCompanion.insert(
              walletPk: const Value<String>('0'),
              name: 'Checking',
              order: 0,
            ),
          );
      await db.into(db.categories).insert(
            CategoriesCompanion.insert(
              categoryPk: const Value<String>('cat-coffee'),
              name: 'Coffee',
              order: 0,
            ),
          );

      late BuildContext capturedContext;
      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: Builder(
            builder: (BuildContext context) {
              capturedContext = context;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      final List<DeepLinkConfirmationDetails> prompts =
          <DeepLinkConfirmationDetails>[];

      // 1. User cancels confirmation -> 0 transactions created.
      final Transaction? cancelled = await processAddTransactionFromParams(
        capturedContext,
        <String, String?>{
          'amount': '-6.50',
          'title': 'Malicious Link Coffee',
          'categoryPk': 'cat-coffee',
          'walletPk': '0',
        },
        targetDatabase: db,
        confirmDeepLink: (BuildContext _, DeepLinkConfirmationDetails d) async {
          prompts.add(d);
          return false;
        },
      );
      expect(cancelled, isNull);
      expect(prompts, hasLength(1));
      expect(prompts.single.amount, -6.50);
      expect(prompts.single.title, 'Malicious Link Coffee');
      expect(await db.select(db.transactions).get(), isEmpty);

      // 2. User approves confirmation -> transaction persisted.
      final Transaction? approved = await processAddTransactionFromParams(
        capturedContext,
        <String, String?>{
          'amount': '-6.50',
          'title': 'Approved Link Coffee',
          'categoryPk': 'cat-coffee',
          'walletPk': '0',
        },
        targetDatabase: db,
        confirmDeepLink: (BuildContext _, DeepLinkConfirmationDetails d) async =>
            true,
      );
      expect(approved, isNotNull);
      final List<Transaction> txs = await db.select(db.transactions).get();
      expect(txs, hasLength(1));
      expect(txs.single.name, 'Approved Link Coffee');
      expect(txs.single.amount, -6.50);
    });
  });
}
