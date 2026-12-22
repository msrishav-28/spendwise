import 'dart:async';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/struct/telemetry.dart';
import 'package:budget/widgets/dropdownSelect.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:budget/widgets/settingsContainers.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

LogService logService = LogService();

class LogService {
  static const int maxLogSize = 12500;
  static const int minLogSize = 10000;

  final List<String> _logs = [];

  final List<String> filterKeywords = [
    "[🌎 Easy Localization] [WARNING]",
  ];

  void log(String message, {bool emitToStdout = true}) {
    if (appStateSettings["logging"] == true) {
      bool shouldLog =
          !filterKeywords.any((keyword) => message.contains(keyword));
      if (shouldLog) {
        _logs.insert(0, "[${DateTime.now()}] : $message");
      }

      if (_logs.length > maxLogSize) {
        _logs.removeRange(minLogSize, _logs.length);
      }
    }

    if (emitToStdout) {
      Zone.root.print(message);
    }
  }

  String exportLogs() {
    return _logs.join('\n');
  }

  List<String> getLogs() => _logs;
}

/// Records an operational diagnostic message with PII/amounts scrubbed without
/// calling bare `print()`. Echoes via [debugPrint] in debug builds only.
void logDebug(Object? message) {
  final String sanitized = TelemetryScrubber.scrubText(message?.toString() ?? '');
  logService.log(sanitized, emitToStdout: false);
  if (kDebugMode) {
    debugPrint(sanitized);
  }
}

/// Runs [body] inside a guarded zone that captures logs and forwards uncaught
/// asynchronous errors to [telemetry] instead of silently dropping them.
void captureLogs(
  FutureOr<void> Function() body, {
  TelemetryService? telemetry,
}) {
  runZonedGuarded(
    () async {
      await body();
    },
    (Object error, StackTrace stackTrace) {
      telemetry?.recordError(
        error,
        stackTrace,
        source: 'zone_guarded',
      );
      if (kDebugMode) {
        debugPrint(
          'Uncaught zone error: '
          '${TelemetryScrubber.scrubText(error.toString())}',
        );
      }
    },
    zoneSpecification: ZoneSpecification(
      print: (Zone self, ZoneDelegate parent, Zone zone, String message) {
        logService.log(message);
      },
    ),
  );
}

class LogPage extends StatelessWidget {
  const LogPage({super.key});

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "Logs",
      backButton: true,
      dragDownToDismiss: true,
      actions: [
        CustomPopupMenuButton(
          showButtons: true,
          keepOutFirst: true,
          items: [
            DropdownItemMenu(
              id: "share-logs",
              label: "info".tr(),
              icon: Icons.copy_all,
              action: () {
                copyToClipboard(logService.exportLogs());
              },
            ),
          ],
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: SettingsContainerSwitch(
            title: "Enable Logging",
            onSwitched: (value) {
              updateSettings("logging", value, updateGlobalState: false);
            },
            initialValue: appStateSettings["logging"] == true,
            icon: appStateSettings["outlinedIcons"]
                ? Icons.summarize_outlined
                : Icons.summarize_rounded,
          ),
        ),
        SliverPadding(
          padding: EdgeInsetsDirectional.symmetric(vertical: 7, horizontal: 13),
          sliver: SliverList(
            delegate: SliverChildBuilderDelegate(
              (BuildContext context, int index) {
                String log = logService.getLogs()[index];
                return Padding(
                  padding: const EdgeInsetsDirectional.only(bottom: 4),
                  child: CodeBlock(
                    text: log,
                    fontSize: 13,
                    textAlign: TextAlign.left,
                    highlight: log.toLowerCase().contains("error"),
                  ),
                );
              },
              childCount: logService.getLogs().length,
            ),
          ),
        ),
      ],
    );
  }
}
