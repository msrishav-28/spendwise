import 'dart:convert';
import 'dart:typed_data';

/// Cross-platform validation & settings sanitization for backup imports/exports.
class DbImportGuard {
  /// Standard 16-byte header for every SQLite 3 database file.
  static final List<int> sqliteMagicHeader =
      utf8.encode('SQLite format 3\x00');

  /// Minimum valid SQLite database size (100-byte file header + page data).
  static const int minSqliteBytes = 100;

  /// Keys that are device-local or carry sensitive auth/notification data and
  /// must never be serialized into exported/synced AppSettings (`R-024`).
  static const Set<String> strippedSettingKeys = <String>{
    'clientID',
    'lastSignedInUserId',
    'capturedNotifications',
    'authToken',
    'accessToken',
    'refreshToken',
    'databaseJustImported',
  };

  /// Verifies that [bytes] is non-empty and begins with `"SQLite format 3\0"`.
  /// Throws [FormatException] if invalid.
  static Future<void> validateSqliteBytes(Uint8List bytes) async {
    if (bytes.length < minSqliteBytes) {
      throw const FormatException(
        'Backup file is too small to be a valid SQLite database.',
      );
    }
    for (int i = 0; i < sqliteMagicHeader.length; i++) {
      if (bytes[i] != sqliteMagicHeader[i]) {
        throw const FormatException(
          'Backup file does not have a valid SQLite format header.',
        );
      }
    }
  }

  /// Returns a shallow copy of [settings] with sensitive/device-local keys
  /// removed before writing into backup exports or cloud sync (`R-024`).
  static Map<String, dynamic> sanitizeSettingsForExport(
    Map<String, dynamic> settings,
  ) {
    final Map<String, dynamic> sanitized = <String, dynamic>{};
    for (final MapEntry<String, dynamic> entry in settings.entries) {
      if (strippedSettingKeys.contains(entry.key)) {
        continue;
      }
      sanitized[entry.key] = entry.value;
    }
    return sanitized;
  }
}
