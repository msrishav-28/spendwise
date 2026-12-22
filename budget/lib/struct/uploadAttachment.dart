import 'dart:async';

import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/globalSnackbar.dart';
import 'package:budget/widgets/openSnackbar.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Legacy Google Drive attachment upload was removed in Spendwise V1 (Task 2.1).
/// Cloud receipt uploads will route through Supabase Storage in Task 3.1.
Future<String?> getPhotoAndUpload({required ImageSource source}) async {
  openSnackbar(
    SnackbarMessage(
      title: "Cloud attachment upload unavailable",
      description:
          "Google Drive attachment upload was removed. Receipt upload will use Spendwise cloud storage.",
      icon: appStateSettings["outlinedIcons"]
          ? Icons.cloud_off_outlined
          : Icons.cloud_off_rounded,
    ),
  );
  return null;
}

Future<String?> getFileAndUpload() async {
  openSnackbar(
    SnackbarMessage(
      title: "Cloud attachment upload unavailable",
      description:
          "Google Drive attachment upload was removed. Receipt upload will use Spendwise cloud storage.",
      icon: appStateSettings["outlinedIcons"]
          ? Icons.cloud_off_outlined
          : Icons.cloud_off_rounded,
    ),
  );
  return null;
}
