// native.dart
import 'package:budget/database/integrity/db_import_guard_io.dart';
import 'package:budget/database/tables.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:drift/native.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;
import 'package:drift/drift.dart';
import 'dart:io';

Future<FinanceDatabase> constructDb(String dbName,
    {Uint8List? initialDataWeb}) async {
  // the LazyDatabase util lets us find the right location for the file async.
  final db = LazyDatabase(() async {
    // put the database file, called db.sqlite here, into the documents folder
    // for your app.
    final dbFolder = await getApplicationDocumentsDirectory();
    final file = File(p.join(dbFolder.path, dbName + '.sqlite'));
    // return NativeDatabase(file);
    QueryExecutor foregroundExecutor = NativeDatabase(file);
    QueryExecutor backgroundExecutor = NativeDatabase.createInBackground(file);
    return MultiExecutor(read: foregroundExecutor, write: backgroundExecutor);
  });
  return FinanceDatabase(db);
}

Future<DBFileInfo> getCurrentDBFileInfo() async {
  final dbFolder = await getApplicationDocumentsDirectory();
  final dbFile = File(p.join(dbFolder.path, 'db.sqlite'));
  final Uint8List dbFileBytes = await DbImportGuardIo.readCheckpointedBytes(
    dbFile: dbFile,
    openDatabase: database,
  );
  final Stream<List<int>> mediaStream =
      Stream.value(List<int>.from(dbFileBytes));

  return DBFileInfo(dbFileBytes, mediaStream);
}

Future overwriteDefaultDB(Uint8List dataStore) async {
  final dbFolder = await getApplicationDocumentsDirectory();
  final dbFile = File(p.join(dbFolder.path, 'db.sqlite'));
  await DbImportGuardIo.replaceDatabaseFileSafe(
    dbFile: dbFile,
    candidateBytes: dataStore,
    closeOpenDatabase: () => database.close(),
  );
  // we need to be able to sync with others after the restore
  await sharedPreferences.setString("dateOfLastSyncedWithClient", "{}");
}

FinanceDatabase constructInMemoryDb() =>
    FinanceDatabase(NativeDatabase.memory());

Future<void> clearStoredDb() async {
  try {
    await database.close();
  } catch (_) {}
  final dbFolder = await getApplicationDocumentsDirectory();
  for (final suffix in const ['', '-wal', '-shm']) {
    final dbFile = File(p.join(dbFolder.path, 'db.sqlite$suffix'));
    if (await dbFile.exists()) {
      await dbFile.delete();
    }
  }
}
