import 'package:budget/struct/app_config.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/showChangelog.dart';
import 'package:budget/widgets/webPersistenceBanner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _initWidgetSettings() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
}

class _FakeAppConfigDataSource implements AppConfigDataSource {
  _FakeAppConfigDataSource({this.record, this.throwError = false});

  final AppConfigRecord? record;
  final bool throwError;

  @override
  Future<AppConfigRecord?> fetchPlatformConfig(String platform) async {
    if (throwError) {
      throw StateError('network offline');
    }
    return record;
  }
}

void main() {
  group('SemanticVersion & parseVersionInt (F-052)', () {
    test('parses semver with build metadata and prerelease identifiers cleanly',
        () {
      final SemanticVersion? v543 = SemanticVersion.tryParse('5.4.3+416');
      final SemanticVersion? v544 = SemanticVersion.tryParse('5.4.4');
      final SemanticVersion? v1210 = SemanticVersion.tryParse('1.2.10');
      final SemanticVersion? v129 = SemanticVersion.tryParse('1.2.9');
      final SemanticVersion? beta = SemanticVersion.tryParse('2.0.0-beta.1');
      final SemanticVersion? release = SemanticVersion.tryParse('2.0.0');

      expect(v543, isNotNull);
      expect(v543!.compareTo(v544!), lessThan(0));
      expect(v1210!.compareTo(v129!), greaterThan(0));
      expect(beta!.compareTo(release!), lessThan(0));
      expect(parseVersionInt('5.4.3+416'), greaterThan(parseVersionInt('5.3.5')));
      expect(parseVersionInt('not-a-version'), 0);
    });
  });

  group('AppConfigChecker (Task 4.3)', () {
    test('returns updateRequired when current version < min_version',
        () async {
      final AppConfigChecker checker = AppConfigChecker(
        dataSource: _FakeAppConfigDataSource(
          record: const AppConfigRecord(
            platform: 'android',
            minVersion: '5.5.0',
            latestVersion: '5.6.0',
          ),
        ),
      );

      final AppVersionStatus status =
          await checker.check(currentVersion: '5.4.3+416', platform: 'android');
      expect(status.urgency, AppVersionUrgency.updateRequired);
      expect(status.needsPrompt, isTrue);
      expect(status.minVersion, '5.5.0');
    });

    test('returns updateAvailable when min_version <= current < latest_version',
        () async {
      final AppConfigChecker checker = AppConfigChecker(
        dataSource: _FakeAppConfigDataSource(
          record: const AppConfigRecord(
            platform: 'web',
            minVersion: '5.4.0',
            latestVersion: '5.6.0',
          ),
        ),
      );

      final AppVersionStatus status =
          await checker.check(currentVersion: '5.4.3+416', platform: 'web');
      expect(status.urgency, AppVersionUrgency.updateAvailable);
      expect(status.needsPrompt, isTrue);
      expect(status.latestVersion, '5.6.0');
    });

    test('returns upToDate when offline/null config or version >= latest',
        () async {
      final AppConfigChecker nullChecker = AppConfigChecker(
        dataSource: _FakeAppConfigDataSource(record: null),
      );
      final AppVersionStatus offlineStatus = await nullChecker.check(
        currentVersion: '5.4.3',
        platform: 'android',
      );
      expect(offlineStatus.urgency, AppVersionUrgency.upToDate);
      expect(offlineStatus.needsPrompt, isFalse);

      final AppConfigChecker okChecker = AppConfigChecker(
        dataSource: _FakeAppConfigDataSource(
          record: const AppConfigRecord(
            platform: 'android',
            minVersion: '5.4.0',
            latestVersion: '5.4.3',
          ),
        ),
      );
      final AppVersionStatus latestStatus = await okChecker.check(
        currentVersion: '5.4.3+416',
        platform: 'android',
      );
      expect(latestStatus.urgency, AppVersionUrgency.upToDate);
      expect(latestStatus.needsPrompt, isFalse);

      final AppConfigChecker errorChecker = AppConfigChecker(
        dataSource: _FakeAppConfigDataSource(throwError: true),
      );
      final AppVersionStatus errorStatus = await errorChecker.check(
        currentVersion: '5.4.3',
        platform: 'android',
      );
      expect(errorStatus.urgency, AppVersionUrgency.upToDate);
      expect(errorStatus.needsPrompt, isFalse);
    });
  });

  group('WebPersistenceNoticeBanner (Task 2.4 Safari ITP warning)', () {
    test('shouldShowWebPersistenceBanner shows only on unsynced web sessions',
        () {
      expect(
        shouldShowWebPersistenceBanner(
          isWeb: true,
          isSignedIn: false,
          dismissed: false,
        ),
        isTrue,
      );
      expect(
        shouldShowWebPersistenceBanner(
          isWeb: false,
          isSignedIn: false,
          dismissed: false,
        ),
        isFalse,
      );
      expect(
        shouldShowWebPersistenceBanner(
          isWeb: true,
          isSignedIn: true,
          dismissed: false,
        ),
        isFalse,
      );
      expect(
        shouldShowWebPersistenceBanner(
          isWeb: true,
          isSignedIn: false,
          dismissed: true,
        ),
        isFalse,
      );
    });

    testWidgets('renders Safari ITP warning and dismisses cleanly on tap',
        (WidgetTester tester) async {
      await _initWidgetSettings();
      bool tappedSignIn = false;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: WebPersistenceNoticeBanner(
              forceShowForTest: true,
              isSignedInOverride: false,
              onSignInTap: () {
                tappedSignIn = true;
              },
            ),
          ),
        ),
      );

      expect(find.text('Local browser storage only'), findsOneWidget);
      await tester.tap(find.text('Sign in to sync'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(tappedSignIn, isTrue);

      await tester.tap(find.text('Dismiss'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Local browser storage only'), findsNothing);
    });
  });
}
