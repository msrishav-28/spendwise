import 'dart:async';

import 'package:budget/main.dart' show buildReleaseErrorCard;
import 'package:budget/struct/logging.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/telemetry.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

class _CapturedEvent {
  _CapturedEvent({
    required this.error,
    required this.stackTrace,
    required this.source,
    required this.context,
  });

  final Object error;
  final StackTrace stackTrace;
  final String? source;
  final Map<String, Object?> context;
}

class _FakeTelemetryReporter implements TelemetryReporter {
  final List<_CapturedEvent> events = <_CapturedEvent>[];

  @override
  void captureException(
    Object error,
    StackTrace stackTrace, {
    String? source,
    Map<String, Object?>? context,
  }) {
    events.add(
      _CapturedEvent(
        error: error,
        stackTrace: stackTrace,
        source: source,
        context: context ?? const <String, Object?>{},
      ),
    );
  }
}

void main() {
  group('TelemetryScrubber', () {
    test('redacts emails, tokens, query secrets, and currency amounts', () {
      // Assemble synthetic tokens at runtime so secret scanners do not flag test fixtures.
      final String syntheticPat = '${'sbp'}_${'1234567890abcdef' * 2}12345678';
      final String syntheticGh = '${'ghp'}_SecretGitHubToken123456';
      final String raw =
          'Failed sync for alice.smith+test@example.com with '
          'Bearer eyJhbGciOiJIUzI1NiJ9.abc.def, '
          'token $syntheticPat, '
          '$syntheticGh, '
          'url https://x.supabase.co/rest/v1?apikey=supersecret&token=xyz999, '
          'amount \$1,234.56 and USD 99.50 and EUR 42.00';

      final String scrubbed = TelemetryScrubber.scrubText(raw);

      expect(scrubbed, isNot(contains('alice.smith+test@example.com')));
      expect(scrubbed, isNot(contains('eyJhbGciOiJIUzI1NiJ9')));
      expect(scrubbed, isNot(contains('1234567890abcdef')));
      expect(scrubbed, isNot(contains('SecretGitHubToken123456')));
      expect(scrubbed, isNot(contains('supersecret')));
      expect(scrubbed, isNot(contains('xyz999')));
      expect(scrubbed, isNot(contains('1,234.56')));
      expect(scrubbed, isNot(contains('99.50')));
      expect(scrubbed, isNot(contains('42.00')));
      expect(scrubbed, contains('[REDACTED_EMAIL]'));
      expect(scrubbed, contains('[REDACTED_TOKEN]'));
      expect(scrubbed, contains('[REDACTED_AMOUNT]'));
    });

    test('scrubs context maps recursively without leaking PII', () {
      final Map<String, Object?> scrubbed = TelemetryScrubber.scrubContext({
        'userEmail': 'bob@company.org',
        'amount': 4500,
        'nested': <String, Object?>{
          'message': 'Paid \$50.00 to carol@test.io',
        },
      });

      expect(scrubbed['userEmail'], '[REDACTED_EMAIL]');
      expect(scrubbed['nested'], isA<Map<String, Object?>>());
      final Map<String, Object?> nested =
          scrubbed['nested']! as Map<String, Object?>;
      expect(nested['message'], isNot(contains('carol@test.io')));
      expect(nested['message'], isNot(contains('50.00')));
    });
  });

  group('TelemetryService and captureLogs', () {
    test('records scrubbed exceptions through injected reporter', () {
      final _FakeTelemetryReporter fakeReporter = _FakeTelemetryReporter();
      final TelemetryService telemetry = TelemetryService(reporter: fakeReporter);

      telemetry.recordError(
        Exception('Sync error for user@example.com on \$19.99'),
        StackTrace.current,
        source: 'unit_test',
        context: const <String, Object?>{'group': 'Trip (\$250.00)'},
      );

      expect(fakeReporter.events, hasLength(1));
      final _CapturedEvent event = fakeReporter.events.single;
      expect(event.source, 'unit_test');
      expect(event.error.toString(), isNot(contains('user@example.com')));
      expect(event.error.toString(), isNot(contains('19.99')));
      expect(event.context['group'].toString(), isNot(contains('250.00')));
    });

    test('captureLogs forwards uncaught async zone errors instead of dropping them',
        () async {
      final _FakeTelemetryReporter fakeReporter = _FakeTelemetryReporter();
      final TelemetryService telemetry = TelemetryService(reporter: fakeReporter);
      final Completer<void> done = Completer<void>();

      captureLogs(
        () async {
          scheduleMicrotask(() {
            try {
              throw StateError('Zone boom for leak@example.com \$88.00');
            } finally {
              if (!done.isCompleted) {
                done.complete();
              }
            }
          });
        },
        telemetry: telemetry,
      );

      await done.future;
      await pumpEventQueue();

      expect(fakeReporter.events, hasLength(1));
      expect(
        fakeReporter.events.single.error.toString(),
        isNot(contains('leak@example.com')),
      );
      expect(
        fakeReporter.events.single.error.toString(),
        isNot(contains('88.00')),
      );
      expect(fakeReporter.events.single.source, 'zone_guarded');
    });
  });

  group('Release ErrorWidget recovery card', () {
    testWidgets('renders visible fallback UI without crashing', (tester) async {
      final FlutterErrorDetails details = FlutterErrorDetails(
        exception: StateError('Boom for alice@example.com'),
        stack: StackTrace.current,
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: buildReleaseErrorCard(details),
          ),
        ),
      );

      expect(
        find.text('Something went wrong rendering this view.'),
        findsOneWidget,
      );
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
    });
  });

  group('SentryTelemetryReporter (Task 0.5)', () {
    test('reports unconfigured when SENTRY_DSN is blank and scrubs payloads',
        () {
      expect(SentryTelemetryReporter.isValidDsn(''), isFalse);
      expect(
        SentryTelemetryReporter.isValidDsn('https://public@o1.ingest.sentry.io/1'),
        isTrue,
      );

      final List<_CapturedEvent> forwarded = <_CapturedEvent>[];
      final SentryTelemetryReporter reporter = SentryTelemetryReporter(
        dsn: 'https://public@o1.ingest.sentry.io/1',
        dispatcher: (
          Object error,
          StackTrace stackTrace, {
          String? source,
          Map<String, Object?>? context,
        }) {
          forwarded.add(
            _CapturedEvent(
              error: error,
              stackTrace: stackTrace,
              source: source,
              context: context ?? const <String, Object?>{},
            ),
          );
        },
      );

      final TelemetryService service = TelemetryService(reporter: reporter);
      service.recordError(
        StateError('Failure for bob@example.com amount \$42.10'),
        StackTrace.current,
        source: 'sentry_unit',
        context: const <String, Object?>{'email': 'bob@example.com'},
      );

      expect(forwarded, hasLength(1));
      expect(forwarded.single.error.toString(), isNot(contains('bob@example.com')));
      expect(forwarded.single.error.toString(), isNot(contains('42.10')));
      expect(forwarded.single.context['email'], '[REDACTED_EMAIL]');
    });
  });

  group('logDebug (Task 3.3 avoid_print cleanup)', () {
    test('scrubs PII and currency amounts before recording into LogService', () {
      final dynamic previousLogging = appStateSettings['logging'];
      final int initialCount = logService.getLogs().length;
      addTearDown(() {
        appStateSettings['logging'] = previousLogging;
        while (logService.getLogs().length > initialCount) {
          logService.getLogs().removeAt(0);
        }
      });

      appStateSettings['logging'] = true;
      logDebug('Saved for alice@spendwise.app amount \$123.45');
      logDebug(null);

      expect(logService.getLogs().length, initialCount + 2);
      final String latestNonNull = logService.getLogs()[1];
      expect(latestNonNull, isNot(contains('alice@spendwise.app')));
      expect(latestNonNull, isNot(contains('123.45')));
      expect(latestNonNull, contains('[REDACTED_EMAIL]'));
      expect(latestNonNull, contains('[REDACTED_AMOUNT]'));
    });
  });
}
