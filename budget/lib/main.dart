import 'package:budget/functions.dart';
import 'package:budget/struct/currencyFunctions.dart';
import 'package:budget/struct/iconObjects.dart';
import 'package:budget/struct/keyboardIntents.dart';
import 'package:budget/struct/logging.dart';
import 'package:budget/struct/telemetry.dart';
import 'package:budget/widgets/fadeIn.dart';
import 'package:budget/struct/languageMap.dart';
import 'package:budget/struct/initializeBiometrics.dart';
import 'package:budget/widgets/util/appLinks.dart';
import 'package:budget/widgets/util/onAppResume.dart';
import 'package:budget/widgets/util/watchForDayChange.dart';
import 'package:budget/widgets/watchAllWallets.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/notificationsGlobal.dart';
import 'package:budget/widgets/navigationSidebar.dart';
import 'package:budget/widgets/globalLoadingProgress.dart';
import 'package:budget/struct/scrollBehaviorOverride.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/struct/initializeNotifications.dart';
import 'package:budget/widgets/navigationFramework.dart';
import 'package:budget/widgets/restartApp.dart';
import 'package:budget/struct/customDelayedCurve.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:budget/colors.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest_all.dart' as tz;
import 'package:timezone/timezone.dart' as tz;
import 'package:flutter_timezone/flutter_timezone.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/sync/supabase_personal_sync.dart';
import 'package:provider/provider.dart';
import 'package:easy_localization/easy_localization.dart';

// Requires hot restart when changed
bool allowDebugFlags = kDebugMode;
bool allowDangerousDebugFlags = kDebugMode;

/// Renders a visible, non-crashing recovery card for release-mode widget build
/// errors rather than hiding failures behind blank space.
Widget buildReleaseErrorCard(FlutterErrorDetails errorDetails) {
  return Builder(
    builder: (BuildContext context) {
      final ColorScheme cs = Theme.of(context).colorScheme;
      return Material(
        color: cs.errorContainer.withValues(alpha: 0.6),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                color: cs.onErrorContainer,
                size: 18,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  "Something went wrong rendering this view.",
                  style: TextStyle(
                    color: cs.onErrorContainer,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    },
  );
}

Future<void> main() async {
  await SentryTelemetryReporter.initAndRun(
    appRunner: (TelemetryService telemetry) async {
      FlutterError.onError = (FlutterErrorDetails details) {
        FlutterError.presentError(details);
        telemetry.recordError(
          details.exception,
          details.stack ?? StackTrace.current,
          source: 'flutter_error',
        );
      };
      PlatformDispatcher.instance.onError = (Object error, StackTrace stack) {
        telemetry.recordError(error, stack, source: 'platform_dispatcher');
        return true;
      };
      captureLogs(() async {
        WidgetsFlutterBinding.ensureInitialized();
        // Spendwise cloud/social backend. No-op (and never throws) until the
        // SUPABASE_URL / SUPABASE_ANON_KEY --dart-defines are provided, so
        // personal finance keeps working fully offline on local Drift.
        await initializeSupabase();
        await EasyLocalization.ensureInitialized();
        sharedPreferences = await SharedPreferences.getInstance();
        database = await constructDb('db');
        notificationPayload = await initializeNotifications();
        entireAppLoaded = false;
        await loadCurrencyJSON();
        await loadLanguageNamesJSON();
        await initializeSettings();
        tz.initializeTimeZones();
        final String? locationName = await FlutterTimezone.getLocalTimezone();
        tz.setLocalLocation(tz.getLocation(locationName ?? "America/New_York"));
        iconObjects.sort((a, b) => (a.mostLikelyCategoryName ?? a.icon)
            .compareTo((b.mostLikelyCategoryName ?? b.icon)));
        setHighRefreshRate();
        final ledger = DriftLocalLedgerBridge(database, sharedPreferences);
        final sync = isSupabaseReady
            ? RuntimePersonalSyncCoordinator(
                authClient: authService,
                dataSource: SupabasePersonalSyncDataSource(supabase, ledger: ledger),
                ledgerBridge: ledger,
                outboxStore: SharedPrefsOutboxStore(sharedPreferences),
              )
            : null;
        runApp(
          Provider<RuntimePersonalSyncCoordinator?>.value(
            value: sync,
            child: InitializeLocalizations(
            child: RestartApp(
              child: InitializeApp(key: appStateKey, telemetry: telemetry),
            ),
            ),
          ),
        );
      }, telemetry: telemetry);
    },
  );
}

GlobalKey<_InitializeAppState> appStateKey = GlobalKey();
GlobalKey<PageNavigationFrameworkState> pageNavigationFrameworkKey =
    GlobalKey();

class InitializeApp extends StatefulWidget {
  InitializeApp({Key? key, this.telemetry}) : super(key: key);

  final TelemetryService? telemetry;

  @override
  State<InitializeApp> createState() => _InitializeAppState();
}

class _InitializeAppState extends State<InitializeApp> {
  void refreshAppState() {
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return App(key: ValueKey("Main App"), telemetry: widget.telemetry);
  }
}

class App extends StatelessWidget {
  const App({Key? key, this.telemetry}) : super(key: key);

  final TelemetryService? telemetry;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      showPerformanceOverlay: kProfileMode,
      localizationsDelegates: context.localizationDelegates,
      supportedLocales: context.supportedLocales,
      locale: context.locale,
      shortcuts: shortcuts,
      actions: keyboardIntents,
      themeAnimationDuration: Duration(milliseconds: 400),
      themeAnimationCurve: CustomDelayedCurve(),
      key: ValueKey('SpendwiseAppMain'),
      title: 'Spendwise',
      theme: getLightTheme(),
      darkTheme: getDarkTheme(),
      scrollBehavior: ScrollBehaviorOverride(),
      themeMode: getSettingConstants(appStateSettings)["theme"],
      home: HandleWillPopScope(
        child: Stack(
          children: [
            Row(
              children: [
                NavigationSidebar(key: sidebarStateKey),
                Expanded(
                    child: Stack(
                  children: [
                    InitialPageRouteNavigator(),
                    GlobalSnackbar(key: snackbarKey),
                  ],
                )),
              ],
            ),
            GlobalLoadingIndeterminate(key: loadingIndeterminateKey),
            GlobalLoadingProgress(key: loadingProgressKey),
          ],
        ),
      ),
      builder: (context, child) {
        if (kReleaseMode) {
          // Visible, logged error UI (Phase 7 hardening, docs/10).
          // Stock Cashew returned a transparent Container which hid release
          // crashes entirely. We now (a) log the error so it lands wherever
          // FlutterError is hooked, and (b) show a minimal but visible card
          // so users know something went wrong rather than seeing blank space.
          ErrorWidget.builder = (FlutterErrorDetails errorDetails) {
            FlutterError.presentError(errorDetails);
            telemetry?.recordError(
              errorDetails.exception,
              errorDetails.stack ?? StackTrace.current,
              source: 'error_widget',
            );
            return buildReleaseErrorCard(errorDetails);
          };
        }

        Widget mainWidget = OnAppResume(
          updateGlobalAppLifecycleState: true,
          onAppResume: () async {
            await setHighRefreshRate();
            if (!context.mounted || appStateSettings['previewDemo'] == true) return;
            await context.read<RuntimePersonalSyncCoordinator?>()?.syncPersonalLedgerNow();
          },
          child: InitializeBiometrics(
            child: InitializeAppLinks(
              child: WatchForDayChange(
                child: WatchSelectedWalletPk(
                  child: WatchAllWallets(
                    child: child ?? SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          ),
        );

        if (kIsWeb) {
          return FadeIn(
              duration: Duration(milliseconds: 1000), child: mainWidget);
        } else {
          return mainWidget;
        }
      },
      // ),
    );
  }
}
