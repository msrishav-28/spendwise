import 'package:budget/functions/csv_safety.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('CsvSafety (F-041, F-044)', () {
    test('neutralizes formula-injection prefixes while preserving pure numbers', () {
      expect(CsvSafety.neutralizeFormulaCell('=CMD("calc")'), "'=CMD(\"calc\")");
      expect(CsvSafety.neutralizeFormulaCell('+1+1'), "'+1+1");
      expect(CsvSafety.neutralizeFormulaCell('-2+3'), "'-2+3");
      expect(CsvSafety.neutralizeFormulaCell('@SUM(A1)'), "'@SUM(A1)");
      expect(CsvSafety.neutralizeFormulaCell('\t=1+1'), "'\t=1+1");
      expect(CsvSafety.neutralizeFormulaCell('\r=1+1'), "'\r=1+1");
      expect(CsvSafety.neutralizeFormulaCell('  =HYPERLINK("x")'), "'  =HYPERLINK(\"x\")");

      // Valid signed numeric amounts and normal text stay untouched
      expect(CsvSafety.neutralizeFormulaCell('-45.50'), '-45.50');
      expect(CsvSafety.neutralizeFormulaCell('1234.56'), '1234.56');
      expect(CsvSafety.neutralizeFormulaCell('Groceries at Trader Joes'), 'Groceries at Trader Joes');
      expect(CsvSafety.neutralizeFormulaCell(''), '');
    });

    test('normalizes CRLF and legacy CR line endings before CSV parsing', () {
      expect(
        CsvSafety.normalizeLineEndings('a,b\r\n1,2\r3,4'),
        'a,b\n1,2\n3,4',
      );
    });

    test('sanitizes saveFile paths against directory traversal', () {
      expect(
        CsvSafety.sanitizeSaveFileName('../../etc/passwd'),
        'passwd',
      );
      expect(
        CsvSafety.sanitizeSaveFileName(r'C:\evil\folder\export:2026?.csv'),
        'export_2026_.csv',
      );
      expect(
        CsvSafety.sanitizeSaveFileName('..'),
        'spendwise-export.csv',
      );
      expect(
        CsvSafety.sanitizeSaveFileName('   '),
        'spendwise-export.csv',
      );
      expect(
        CsvSafety.sanitizeSaveFileName('spendwise-report.csv'),
        'spendwise-report.csv',
      );
    });

    test('validates Google Sheets URLs strictly before fetching CSV', () {
      final Uri? uri = CsvSafety.buildValidatedGoogleSheetsCsvUri(
        'https://docs.google.com/spreadsheets/d/1Eiib2fiaC8SNdau8T8TBQql-wyWXVYOLJY-7Ycuky4I/edit?usp=sharing',
      );
      expect(uri, isNotNull);
      expect(uri!.scheme, 'https');
      expect(uri.host, 'docs.google.com');
      expect(
        uri.path,
        '/spreadsheets/d/1Eiib2fiaC8SNdau8T8TBQql-wyWXVYOLJY-7Ycuky4I/gviz/tq',
      );
      expect(uri.queryParameters['tqx'], 'out:csv');

      expect(
        CsvSafety.buildValidatedGoogleSheetsCsvUri(
          'http://docs.google.com/spreadsheets/d/abc123/edit',
        ),
        isNull,
      );
      expect(
        CsvSafety.buildValidatedGoogleSheetsCsvUri(
          'https://evil.example.com/spreadsheets/d/abc123/edit',
        ),
        isNull,
      );
      expect(
        CsvSafety.buildValidatedGoogleSheetsCsvUri(
          'https://docs.google.com/spreadsheets/d/bad?id/edit',
        ),
        isNull,
      );
    });
  });
}
