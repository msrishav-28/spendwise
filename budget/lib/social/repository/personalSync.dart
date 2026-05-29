import 'dart:io';

import 'package:budget/database/tables.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/syncClient.dart'
    show SyncLog, getDateOfLastSyncedWithClient, setDateOfLastSyncedWithClient;
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Personal-data sync over Supabase Storage.
///
/// Each device uploads its full SQLite snapshot to `personal-sync/<uid>/<clientID>.sqlite`
/// (RLS restricts a user to their own folder). To pull, we download each *other*
/// device's snapshot, open it as a second Drift DB, and merge new rows via the
/// EXISTING delta-sync engine (`getAllNewX` + `processSyncLogs`) — identical to
/// the old Google-Drive sync, so no fragile JSON/converter-column mapping. Local
/// Drift stays the offline store; Supabase Storage is the durable cloud copy.
///
/// NOTE: end-to-end multi-device behaviour needs runtime testing with two
/// signed-in devices; the merge path itself is the app's proven sync code.
class PersonalSync {
  static const String _bucket = 'personal-sync';
  bool _busy = false;

  bool get _ready => isSupabaseReady && authService.isSignedIn;
  String get _uid => authService.currentUserId!;
  String get _myPath => '$_uid/$clientID.sqlite';

  /// Upload this device's current DB snapshot (overwrites the previous one).
  Future<bool> uploadSnapshot() async {
    if (!_ready) return false;
    final info = await getCurrentDBFileInfo();
    final bytes = Uint8List.fromList(List<int>.from(info.dbFileBytes));
    await supabase.storage.from(_bucket).uploadBinary(
          _myPath,
          bytes,
          fileOptions: const FileOptions(upsert: true, contentType: 'application/x-sqlite3'),
        );
    return true;
  }

  /// Download peers' snapshots and merge any rows newer than our last sync.
  Future<bool> pullFromPeers() async {
    if (!_ready) return false;
    final List<FileObject> files =
        await supabase.storage.from(_bucket).list(path: _uid);

    for (final file in files) {
      final name = file.name;
      if (!name.endsWith('.sqlite')) continue;
      if (name == '$clientID.sqlite') continue; // skip our own snapshot

      final peerId = name.substring(0, name.length - '.sqlite'.length);
      final remoteModified = _parseUpdatedAt(file);
      final lastSynced = await getDateOfLastSyncedWithClient(peerId);
      if (remoteModified != null && !remoteModified.isAfter(lastSynced)) {
        continue; // nothing new from this peer
      }

      final bytes = await supabase.storage.from(_bucket).download('$_uid/$name');
      final FinanceDatabase peerDb = await _openSnapshot(bytes);
      try {
        await database.processSyncLogs(await _collectSyncLogs(peerDb, lastSynced));
      } finally {
        await peerDb.close();
      }
      await setDateOfLastSyncedWithClient(
          peerId, remoteModified ?? DateTime.now());
    }
    return true;
  }

  /// Full sync cycle: push our snapshot, then pull/merge peers'.
  Future<bool> syncNow() async {
    if (!_ready || _busy) return false;
    _busy = true;
    try {
      await uploadSnapshot();
      await pullFromPeers();
      return true;
    } catch (e) {
      if (kDebugMode) debugPrint('PersonalSync.syncNow failed: $e');
      return false;
    } finally {
      _busy = false;
    }
  }

  // --- internals ---------------------------------------------------------

  DateTime? _parseUpdatedAt(FileObject file) {
    final raw = file.updatedAt ?? file.createdAt;
    if (raw == null) return null;
    return DateTime.tryParse(raw)?.toLocal();
  }

  Future<FinanceDatabase> _openSnapshot(Uint8List bytes) async {
    if (kIsWeb) {
      return constructDb('syncdb', initialDataWeb: bytes);
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File(p.join(dir.path, 'syncdb.sqlite'));
    await file.writeAsBytes(bytes);
    return constructDb('syncdb');
  }

  /// Build the SyncLog list from a peer DB (new/updated rows + delete logs since
  /// [lastSynced]) — mirrors the merge in the legacy Drive syncClient.
  Future<List<SyncLog>> _collectSyncLogs(
      FinanceDatabase db, DateTime lastSynced) async {
    final logs = <SyncLog>[];

    for (final w in await db.getAllNewWallets(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.TransactionWallet,
          pk: w.walletPk,
          itemToUpdate: w,
          transactionDateTime: w.dateTimeModified));
    }
    for (final c in await db.getAllNewCategories(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.TransactionCategory,
          pk: c.categoryPk,
          itemToUpdate: c,
          transactionDateTime: c.dateTimeModified));
    }
    for (final b in await db.getAllNewBudgets(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.Budget,
          pk: b.budgetPk,
          itemToUpdate: b,
          transactionDateTime: b.dateTimeModified));
    }
    for (final l in await db.getAllNewCategoryBudgetLimits(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.CategoryBudgetLimit,
          pk: l.categoryLimitPk,
          itemToUpdate: l,
          transactionDateTime: l.dateTimeModified));
    }
    for (final t in await db.getAllNewTransactions(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.Transaction,
          pk: t.transactionPk,
          itemToUpdate: t,
          transactionDateTime: t.dateTimeModified));
    }
    for (final tt in await db.getAllNewAssociatedTitles(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.TransactionAssociatedTitle,
          pk: tt.associatedTitlePk,
          itemToUpdate: tt,
          transactionDateTime: tt.dateTimeModified));
    }
    for (final s in await db.getAllNewScannerTemplates(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.ScannerTemplate,
          pk: s.scannerTemplatePk,
          itemToUpdate: s,
          transactionDateTime: s.dateTimeModified));
    }
    for (final o in await db.getAllNewObjectives(lastSynced)) {
      logs.add(SyncLog(
          updateLogType: UpdateLogType.Objective,
          pk: o.objectivePk,
          itemToUpdate: o,
          transactionDateTime: o.dateTimeModified));
    }
    for (final d in await db.getAllNewDeleteLogs(lastSynced)) {
      logs.add(SyncLog(
          deleteLogType: d.type,
          pk: d.entryPk,
          transactionDateTime: d.dateTimeModified));
    }
    return logs;
  }
}

/// Shared singleton (matches the app's existing global-instance style).
final PersonalSync personalSync = PersonalSync();
