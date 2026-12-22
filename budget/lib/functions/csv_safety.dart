import 'package:path/path.dart' as p;

/// Pure CSV export/import safety and filename path-traversal guards (`F-041`, `F-044`).
class CsvSafety {
  CsvSafety._();

  static final RegExp _formulaLeadingChars = RegExp(r'^[\s]*[=+\-@\t\r]');
  static final RegExp _pureDecimalNumber = RegExp(r'^[+-]?\d+(?:\.\d+)?$');
  static final RegExp _spreadsheetIdPattern = RegExp(r'^[a-zA-Z0-9_-]{4,128}$');
  static final RegExp _unsafeFileNameChars = RegExp(r'[\x00-\x1F\\/:*?"<>|]');

  /// Prefixes dangerous spreadsheet formula triggers (`=`, `+`, `-`, `@`, `\t`, `\r`)
  /// with a single quote while keeping pure signed numbers untouched.
  static String neutralizeFormulaCell(String rawValue) {
    if (rawValue.isEmpty) return rawValue;
    final String trimmed = rawValue.trim();
    if (_pureDecimalNumber.hasMatch(trimmed)) return rawValue;
    if (_formulaLeadingChars.hasMatch(rawValue) ||
        rawValue.startsWith('\t') ||
        rawValue.startsWith('\r')) {
      return "'$rawValue";
    }
    return rawValue;
  }

  /// Normalizes Windows CRLF and legacy CR line endings before CSV parsing.
  static String normalizeLineEndings(String rawCsv) {
    return rawCsv.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  /// Strips directory components and unsafe characters from user/generated filenames.
  static String sanitizeSaveFileName(
    String rawFileName, {
    String fallback = 'spendwise-export.csv',
  }) {
    final String normalized = rawFileName.replaceAll('\\', '/');
    final String base = p.basename(normalized).trim();
    if (base.isEmpty || base == '.' || base == '..') {
      return fallback;
    }
    final String sanitized = base
        .replaceAll(_unsafeFileNameChars, '_')
        .replaceAll('..', '_');
    if (sanitized.isEmpty || sanitized == '.' || sanitized == '_') {
      return fallback;
    }
    return sanitized;
  }

  /// Strictly validates an HTTPS Google Sheets URL and builds its CSV export URI.
  static Uri? buildValidatedGoogleSheetsCsvUri(String rawUrl) {
    final Uri? parsed = Uri.tryParse(rawUrl.trim());
    if (parsed == null) return null;
    if (parsed.scheme != 'https' || parsed.host != 'docs.google.com') {
      return null;
    }
    final List<String> segments = parsed.pathSegments;
    final int dIdx = segments.indexOf('d');
    if (segments.isEmpty ||
        segments.first != 'spreadsheets' ||
        dIdx == -1 ||
        dIdx + 1 >= segments.length) {
      return null;
    }
    final String sheetId = segments[dIdx + 1];
    if (!_spreadsheetIdPattern.hasMatch(sheetId)) {
      return null;
    }
    return Uri.https(
      'docs.google.com',
      '/spreadsheets/d/$sheetId/gviz/tq',
      const <String, String>{'tqx': 'out:csv'},
    );
  }
}
