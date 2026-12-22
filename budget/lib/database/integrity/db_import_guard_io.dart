import 'dart:io';

import 'package:budget/database/integrity/db_import_guard.dart';
import 'package:budget/database/tables.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

class _ReadOnlyProbeDatabase extends GeneratedDatabase {
  _ReadOnlyProbeDatabase(super.e);

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (Migrator m) async {},
        onUpgrade: (Migrator m, int from, int to) async {},
      );
}

/// Native filesystem SQLite integrity verification and atomic DB swap (`F-028`).
class DbImportGuardIo {
  static const List<String> _requiredCoreTables = <String>[
    'transactions',
    'wallets',
    'categories',
  ];

  /// Writes [candidateBytes] to a staging file, verifies SQLite header,
  /// `PRAGMA integrity_check`, and core tables before atomically replacing
  /// [dbFile] and removing stale `-wal`/`-shm` sidecars.
  static Future<void> replaceDatabaseFileSafe({
    required File dbFile,
    required Uint8List candidateBytes,
    Future<void> Function()? closeOpenDatabase,
  }) async {
    await DbImportGuard.validateSqliteBytes(candidateBytes);

    final Directory stagingDir =
        await Directory.systemTemp.createTemp('spendwise_db_verify_');
    final File stagingFile = File('${stagingDir.path}/candidate.sqlite');
    _ReadOnlyProbeDatabase? probe;
    try {
      await stagingFile.writeAsBytes(candidateBytes, flush: true);
      probe = _ReadOnlyProbeDatabase(NativeDatabase(stagingFile));

      final List<QueryRow> checkRows =
          await probe.customSelect('PRAGMA integrity_check').get();
      if (checkRows.isEmpty ||
          checkRows.first.data['integrity_check']?.toString().toLowerCase() !=
              'ok') {
        throw const FormatException(
          'Backup database failed SQLite PRAGMA integrity_check.',
        );
      }

      final List<QueryRow> tables = await probe
          .customSelect(
            "SELECT name FROM sqlite_master WHERE type = 'table' "
            "AND name IN ('transactions', 'wallets', 'categories')",
          )
          .get();
      final Set<String> foundNames =
          tables.map((QueryRow row) => row.data['name'].toString()).toSet();
      if (!foundNames.containsAll(_requiredCoreTables)) {
        throw const FormatException(
          'Backup database is missing required Spendwise tables.',
        );
      }
    } catch (error) {
      if (error is FormatException) {
        rethrow;
      }
      throw FormatException('Backup file could not be verified as SQLite: $error');
    } finally {
      await probe?.close();
      if (await stagingDir.exists()) {
        await stagingDir.delete(recursive: true);
      }
    }

    if (closeOpenDatabase != null) {
      await closeOpenDatabase();
    }

    final File walFile = File('${dbFile.path}-wal');
    final File shmFile = File('${dbFile.path}-shm');
    if (await walFile.exists()) {
      await walFile.delete();
    }
    if (await shmFile.exists()) {
      await shmFile.delete();
    }

    final File tempTarget = File('${dbFile.path}.restore_tmp');
    await tempTarget.writeAsBytes(candidateBytes, flush: true);
    if (await dbFile.exists()) {
      await dbFile.delete();
    }
    await tempTarget.rename(dbFile.path);
  }

  /// Checkpoints WAL data onto [dbFile] before exporting raw bytes so recent
  /// transactions committed to `-wal` are included in backups.
  static Future<Uint8List> readCheckpointedBytes({
    required File dbFile,
    FinanceDatabase? openDatabase,
  }) async {
    if (openDatabase != null) {
      await openDatabase.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
    }
    return dbFile.readAsBytes();
  }
}
