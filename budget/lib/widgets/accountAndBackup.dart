import 'dart:io';

import 'package:budget/database/platform/shared.dart';
import 'package:budget/functions.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/importDB.dart';
import 'package:budget/widgets/openPopup.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../main.dart';

Future<bool> checkConnection() async {
  if (kIsWeb) return true;
  try {
    final result = await InternetAddress.lookup('example.com');
    return result.isNotEmpty && result[0].rawAddress.isNotEmpty;
  } on SocketException {
    return false;
  }
}

Future<void> forceDeleteDB() async {
  await clearStoredDb();
}

bool openDatabaseCorruptedPopup(BuildContext context) {
  if (!isDatabaseCorrupted) return false;
  openPopup(
    context,
    icon: appStateSettings["outlinedIcons"]
        ? Icons.heart_broken_outlined
        : Icons.heart_broken_rounded,
    title: "database-corrupted".tr(),
    description: "database-corrupted-description".tr(),
    descriptionWidget: CodeBlock(
      text: databaseCorruptedError,
    ),
    barrierDismissible: false,
    onSubmit: () async {
      popRoute(context);
      await importDB(context, ignoreOverwriteWarning: true);
    },
    onSubmitLabel: "import-backup".tr(),
    onCancel: () async {
      popRoute(context);
      await openLoadingPopupTryCatch(() async {
        await forceDeleteDB();
        final prefs = await SharedPreferences.getInstance();
        await prefs.clear();
      });
      if (!context.mounted) return;
      restartAppPopup(context);
    },
    onCancelLabel: "reset".tr(),
  );
  lockAppWaitForRestart = true;
  appStateKey.currentState?.refreshAppState();
  return true;
}
