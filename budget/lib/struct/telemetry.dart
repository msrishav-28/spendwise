import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// Signature used by [SentryTelemetryReporter] to deliver already-scrubbed
/// exception payloads. Exposed for deterministic unit testing.
typedef TelemetryEventDispatcher = void Function(
  Object error,
  StackTrace stackTrace, {
  String? source,
  Map<String, Object?>? context,
});

/// Sink for error telemetry (implemented by Sentry once configured via DSN).
abstract class TelemetryReporter {
  /// Dispatches an already-redacted exception and context payload.
  void captureException(
    Object error,
    StackTrace stackTrace, {
    String? source,
    Map<String, Object?>? context,
  });
}

/// Default no-op reporter used until an external crash backend is configured.
class NoopTelemetryReporter implements TelemetryReporter {
  const NoopTelemetryReporter();

  @override
  void captureException(
    Object error,
    StackTrace stackTrace, {
    String? source,
    Map<String, Object?>? context,
  }) {}
}

/// Sentry-backed reporter that strips PII, tokens, and monetary amounts before
/// dispatching exceptions.
class SentryTelemetryReporter implements TelemetryReporter {
  SentryTelemetryReporter({
    required this.dsn,
    TelemetryEventDispatcher? dispatcher,
  }) : _dispatcher = dispatcher;

  /// Compile-time Sentry DSN injected via `--dart-define=SENTRY_DSN=...`.
  static const String envDsn = String.fromEnvironment('SENTRY_DSN');

  final String dsn;
  final TelemetryEventDispatcher? _dispatcher;

  /// Returns true when [dsn] parses cleanly as a non-empty HTTP/HTTPS URI.
  static bool isValidDsn(String dsn) {
    final String trimmed = dsn.trim();
    if (trimmed.isEmpty) return false;
    final Uri? parsed = Uri.tryParse(trimmed);
    return parsed != null &&
        (parsed.scheme == 'https' || parsed.scheme == 'http') &&
        parsed.host.isNotEmpty;
  }

  /// Scrubs any PII or monetary values out of a [SentryEvent] before send.
  static SentryEvent? scrubSentryEvent(SentryEvent event, Hint hint) {
    final SentryMessage? msg = event.message;
    final SentryMessage? scrubbedMessage = msg == null
        ? null
        : SentryMessage(
            TelemetryScrubber.scrubText(msg.formatted),
            template: msg.template == null
                ? null
                : TelemetryScrubber.scrubText(msg.template!),
            params: msg.params
                ?.map((dynamic p) => TelemetryScrubber.scrubText(p.toString()))
                .toList(),
          );
    final List<SentryException>? scrubbedExceptions = event.exceptions
        ?.map(
          (SentryException ex) => ex.copyWith(
            value: ex.value == null
                ? null
                : TelemetryScrubber.scrubText(ex.value!),
          ),
        )
        .toList();
    return event.copyWith(
      message: scrubbedMessage,
      exceptions: scrubbedExceptions,
      user: null,
      breadcrumbs: null,
    );
  }

  /// Initializes SentryFlutter when a valid [dsn] is supplied, otherwise runs
  /// [appRunner] with a zero-overhead [NoopTelemetryReporter].
  static Future<void> initAndRun({
    String dsn = envDsn,
    required Future<void> Function(TelemetryService telemetry) appRunner,
  }) async {
    if (!isValidDsn(dsn)) {
      await appRunner(
        TelemetryService(reporter: const NoopTelemetryReporter()),
      );
      return;
    }

    final TelemetryService telemetry = TelemetryService(
      reporter: SentryTelemetryReporter(dsn: dsn),
    );
    await SentryFlutter.init(
      (SentryFlutterOptions options) {
        options.dsn = dsn.trim();
        options.sendDefaultPii = false;
        options.tracesSampleRate = 0.0;
        options.beforeSend = scrubSentryEvent;
      },
      appRunner: () => appRunner(telemetry),
    );
  }

  @override
  void captureException(
    Object error,
    StackTrace stackTrace, {
    String? source,
    Map<String, Object?>? context,
  }) {
    if (!isValidDsn(dsn)) return;
    final TelemetryEventDispatcher? injected = _dispatcher;
    if (injected != null) {
      injected(
        error,
        stackTrace,
        source: source,
        context: context,
      );
      return;
    }
    unawaited(
      Sentry.captureException(
        TelemetryScrubber.scrubText(error.toString()),
        stackTrace: stackTrace,
        withScope: (Scope scope) {
          if (source != null) {
            scope.setTag('telemetry_source', source);
          }
          final Map<String, Object?> safeContext =
              TelemetryScrubber.scrubContext(context);
          if (safeContext.isNotEmpty) {
            scope.setContexts('safe_context', safeContext);
          }
        },
      ),
    );
  }
}

/// Sanitizes error messages and context maps so PII, auth secrets, and
/// monetary amounts never leave the device in logs or crash reports.
class TelemetryScrubber {
  static final RegExp _emailPattern = RegExp(
    r'\b[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}\b',
  );
  static final RegExp _jwtPattern = RegExp(
    r'\beyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]*\b',
  );
  static final RegExp _patPattern = RegExp(
    r'\b(?:sbp|ghp|gho|ghu|ghs|ghr|github_pat)_[A-Za-z0-9_]+\b',
  );
  static final RegExp _bearerPattern = RegExp(
    r'\bBearer\s+[A-Za-z0-9._~+/=\-]+',
    caseSensitive: false,
  );
  static final RegExp _querySecretPattern = RegExp(
    r'([?&](?:apikey|api_key|token|access_token|refresh_token|secret|password|authorization)=)[^&\s]+',
    caseSensitive: false,
  );
  static final RegExp _currencyAmountPattern = RegExp(
    r'(?:[$€£¥₹]|USD|EUR|GBP|INR|CAD|AUD|JPY|KWD|BHD)\s*\d[\d,]*(?:\.\d+)?',
  );
  static final RegExp _sensitiveKeyPattern = RegExp(
    r'(?:email|token|secret|password|authorization|apikey|api_key|amount|balance)',
    caseSensitive: false,
  );

  /// Redacts emails, tokens, query secrets, and currency amounts from [input].
  static String scrubText(String input) {
    if (input.isEmpty) return input;
    return input
        .replaceAll(_emailPattern, '[REDACTED_EMAIL]')
        .replaceAll(_bearerPattern, 'Bearer [REDACTED_TOKEN]')
        .replaceAll(_jwtPattern, '[REDACTED_TOKEN]')
        .replaceAll(_patPattern, '[REDACTED_TOKEN]')
        .replaceAllMapped(
          _querySecretPattern,
          (Match m) => '${m.group(1)}[REDACTED_TOKEN]',
        )
        .replaceAll(_currencyAmountPattern, '[REDACTED_AMOUNT]');
  }

  /// Recursively redacts values inside a structured telemetry context map.
  static Map<String, Object?> scrubContext(Map<String, Object?>? context) {
    if (context == null || context.isEmpty) {
      return const <String, Object?>{};
    }
    final Map<String, Object?> out = <String, Object?>{};
    for (final MapEntry<String, Object?> entry in context.entries) {
      out[entry.key] = _scrubValue(entry.value, key: entry.key);
    }
    return out;
  }

  static Object? _scrubValue(Object? value, {String? key}) {
    if (value == null) return null;
    if (value is String) {
      return scrubText(value);
    }
    if (key != null && _sensitiveKeyPattern.hasMatch(key) && value is num) {
      return '[REDACTED_AMOUNT]';
    }
    if (value is Map<String, Object?>) {
      return scrubContext(value);
    }
    if (value is Map) {
      return <String, Object?>{
        for (final MapEntry<Object?, Object?> e in value.entries)
          e.key.toString(): _scrubValue(e.value, key: e.key.toString()),
      };
    }
    if (value is Iterable) {
      return value.map((Object? item) => _scrubValue(item)).toList();
    }
    if (value is num || value is bool) {
      return value;
    }
    return scrubText(value.toString());
  }
}

/// Coordinates exception scrubbing and dispatch through an injected reporter.
class TelemetryService {
  TelemetryService({required TelemetryReporter reporter})
      : _reporter = reporter;

  final TelemetryReporter _reporter;

  /// Scrubs [error] and [context] before passing them to the active reporter.
  void recordError(
    Object error,
    StackTrace stackTrace, {
    String? source,
    Map<String, Object?>? context,
  }) {
    final String safeMessage = TelemetryScrubber.scrubText(error.toString());
    final Map<String, Object?> safeContext =
        TelemetryScrubber.scrubContext(context);
    try {
      _reporter.captureException(
        safeMessage,
        stackTrace,
        source: source,
        context: safeContext,
      );
    } catch (reporterError) {
      if (kDebugMode) {
        debugPrint(
          'Telemetry reporter failed: '
          '${TelemetryScrubber.scrubText(reporterError.toString())}',
        );
      }
    }
  }
}
