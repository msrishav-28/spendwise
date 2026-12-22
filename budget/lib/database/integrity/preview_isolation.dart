import 'package:budget/database/tables.dart';

/// Manages an isolated in-memory database while Preview Demo Mode is active so
/// preview wallets/transactions/DeleteLogs never mutate the user's live DB (`F-027`).
class PreviewDatabaseSession {
  PreviewDatabaseSession._({
    required this.liveDatabase,
    required this.previewDatabase,
  });

  final FinanceDatabase liveDatabase;
  final FinanceDatabase previewDatabase;

  /// Enters Preview Mode using an ephemeral in-memory [FinanceDatabase] built
  /// via [constructInMemoryDb] (or optional [createPreviewDb] for tests).
  static PreviewDatabaseSession enter({
    required FinanceDatabase liveDatabase,
    FinanceDatabase Function()? createPreviewDb,
  }) {
    final FinanceDatabase previewDb =
        createPreviewDb != null ? createPreviewDb() : constructInMemoryDb();
    return PreviewDatabaseSession._(
      liveDatabase: liveDatabase,
      previewDatabase: previewDb,
    );
  }

  /// Closes the temporary preview DB and returns the untouched [liveDatabase].
  Future<FinanceDatabase> exit() async {
    await previewDatabase.close();
    return liveDatabase;
  }
}
