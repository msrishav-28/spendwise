import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:budget/database/integrity/db_import_guard.dart';
import 'package:budget/database/integrity/db_import_guard_io.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('DbImportGuard byte and SQLite integrity checks (F-028)', () {
    test('rejects empty, non-SQLite, and truncated headers', () async {
      await expectLater(
        DbImportGuard.validateSqliteBytes(Uint8List(0)),
        throwsFormatException,
      );
      await expectLater(
        DbImportGuard.validateSqliteBytes(
          Uint8List.fromList(utf8.encode('not a sqlite file at all')),
        ),
        throwsFormatException,
      );
      final Uint8List headerOnly =
          Uint8List.fromList(utf8.encode('SQLite format 3\x00'));
      await expectLater(
        DbImportGuard.validateSqliteBytes(headerOnly),
        throwsFormatException,
      );
    });

    test('rejects corrupted SQLite payload without overwriting live DB files',
        () async {
      final Directory dir =
          await Directory.systemTemp.createTemp('spendwise_import_corrupt_');
      try {
        final File liveDb = File('${dir.path}/db.sqlite');
        final Uint8List originalBytes =
            Uint8List.fromList(utf8.encode('LIVE_DB_SENTINEL'));
        await liveDb.writeAsBytes(originalBytes);

        // Valid SQLite magic header followed by garbage bytes.
        final Uint8List corrupt = Uint8List(4096);
        corrupt.setRange(0, 16, utf8.encode('SQLite format 3\x00'));
        corrupt.setRange(16, 32, List<int>.filled(16, 0xFF));

        await expectLater(
          DbImportGuardIo.replaceDatabaseFileSafe(
            dbFile: liveDb,
            candidateBytes: corrupt,
          ),
          throwsFormatException,
        );

        expect(await liveDb.readAsBytes(), equals(originalBytes));
      } finally {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    });

    test(
        'accepts valid FinanceDatabase file and deletes stale -wal/-shm sidecars',
        () async {
      final Directory dir =
          await Directory.systemTemp.createTemp('spendwise_import_valid_');
      try {
        final File backupFile = File('${dir.path}/backup.sqlite');
        final FinanceDatabase seedDb =
            FinanceDatabase(NativeDatabase(backupFile));
        await seedDb.select(seedDb.wallets).get();
        await seedDb.close();
        final Uint8List validBytes = await backupFile.readAsBytes();

        final File liveDb = File('${dir.path}/db.sqlite');
        final File walFile = File('${dir.path}/db.sqlite-wal');
        final File shmFile = File('${dir.path}/db.sqlite-shm');
        await liveDb.writeAsBytes(Uint8List.fromList(<int>[1, 2, 3]));
        await walFile.writeAsBytes(Uint8List.fromList(<int>[4, 5, 6]));
        await shmFile.writeAsBytes(Uint8List.fromList(<int>[7, 8, 9]));

        await DbImportGuardIo.replaceDatabaseFileSafe(
          dbFile: liveDb,
          candidateBytes: validBytes,
        );

        expect(await liveDb.readAsBytes(), equals(validBytes));
        expect(await walFile.exists(), isFalse);
        expect(await shmFile.exists(), isFalse);
      } finally {
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      }
    });
  });

  group('Settings export sanitization (R-024)', () {
    test('strips device-local and auth/notification keys before backup', () {
      final Map<String, dynamic> input = <String, dynamic>{
        'theme': 'dark',
        'accentColor': '0xff123456',
        'clientID': 'device-12345',
        'lastSignedInUserId': 'user-uuid-secret',
        'capturedNotifications': <String>['OTP: 999999'],
        'authToken': 'secret-token',
        'accessToken': 'jwt-access',
        'refreshToken': 'jwt-refresh',
        'databaseJustImported': true,
      };

      final Map<String, dynamic> sanitized =
          DbImportGuard.sanitizeSettingsForExport(input);

      expect(sanitized['theme'], 'dark');
      expect(sanitized['accentColor'], '0xff123456');
      expect(sanitized.containsKey('clientID'), isFalse);
      expect(sanitized.containsKey('lastSignedInUserId'), isFalse);
      expect(sanitized.containsKey('capturedNotifications'), isFalse);
      expect(sanitized.containsKey('authToken'), isFalse);
      expect(sanitized.containsKey('accessToken'), isFalse);
      expect(sanitized.containsKey('refreshToken'), isFalse);
      expect(sanitized.containsKey('databaseJustImported'), isFalse);
    });
  });
}
