/// Core contracts and immutable value types for incremental Postgres personal sync
/// (replaces the retired `ADR-014` full-SQLite-blob snapshot approach).
///
/// Zero global singletons live here; every runtime dependency is injected.
enum PersonalEntityType {
  wallet,
  category,
  budget,
  categoryBudgetLimit,
  transaction,
  associatedTitle,
  objective,
}

/// Canonical representation of a synced personal ledger row aligned with
/// `0001_core_profiles_and_personal.sql` (`amount_minor`, ISO-4217 `currency`,
/// monotonic `server_seq`, optimistic `version`, and `deleted_at` tombstones).
class SyncRecord {
  const SyncRecord({
    required this.entityType,
    required this.localPk,
    required this.version,
    required this.serverSeq,
    required this.updatedAt,
    required this.payload,
    this.remoteId,
    this.idempotencyKey,
    this.deletedAt,
  });

  final PersonalEntityType entityType;
  final String localPk;
  final String? remoteId;
  final int version;
  final int serverSeq;
  final String? idempotencyKey;
  final DateTime updatedAt;
  final DateTime? deletedAt;
  final Map<String, Object?> payload;

  bool get isDeleted => deletedAt != null;
}

/// Pending local write queued for upload to Supabase Postgres.
class OutboxMutation {
  const OutboxMutation({
    required this.mutationId,
    required this.entityType,
    required this.localPk,
    required this.idempotencyKey,
    required this.baseVersion,
    required this.isDelete,
    required this.payload,
    required this.queuedAt,
    this.retryCount = 0,
  });

  final String mutationId;
  final PersonalEntityType entityType;
  final String localPk;
  final String idempotencyKey;
  final int baseVersion;
  final bool isDelete;
  final Map<String, Object?> payload;
  final DateTime queuedAt;
  final int retryCount;

  OutboxMutation incrementRetry() => OutboxMutation(
        mutationId: mutationId,
        entityType: entityType,
        localPk: localPk,
        idempotencyKey: idempotencyKey,
        baseVersion: baseVersion,
        isDelete: isDelete,
        payload: payload,
        queuedAt: queuedAt,
        retryCount: retryCount + 1,
      );
}

class SyncPullBatch {
  const SyncPullBatch({
    required this.records,
    required this.maxServerSeq,
    required this.hasMore,
  });

  final List<SyncRecord> records;
  final int maxServerSeq;
  final bool hasMore;
}

enum SyncPushStatus {
  applied,
  conflict,
  rejected,
}

class SyncPushResult {
  const SyncPushResult({
    required this.status,
    this.authoritativeRecord,
    this.errorMessage,
  });

  final SyncPushStatus status;
  final SyncRecord? authoritativeRecord;
  final String? errorMessage;
}

enum SyncStatus {
  succeeded,
  skippedSignedOut,
  skippedInFlight,
  abortedAccountMismatch,
}

class SyncOutcome {
  const SyncOutcome({
    required this.status,
    this.pulledCount = 0,
    this.pushedCount = 0,
    this.conflictsResolved = 0,
    this.failedPushCount = 0,
    this.lastServerSeq = 0,
  });

  final SyncStatus status;
  final int pulledCount;
  final int pushedCount;
  final int conflictsResolved;
  final int failedPushCount;
  final int lastServerSeq;
}

/// Callback invoked when the signed-in user differs from the local ledger owner.
typedef ConfirmAccountSwitch = Future<bool> Function({
  required String previousUserId,
  required String nextUserId,
});

abstract interface class AuthClient {
  String? get currentUserId;
  bool get isSignedIn;
}

abstract interface class Clock {
  DateTime nowUtc();
}

abstract interface class PersonalSyncDataSource {
  Future<SyncPullBatch> pullChanges({
    required String userId,
    required int sinceServerSeq,
    int limit = 200,
  });

  Future<SyncPushResult> pushMutation({
    required String userId,
    required OutboxMutation mutation,
  });
}

abstract interface class LocalLedgerBridge {
  Future<String?> getBoundUserId();
  Future<void> setBoundUserId(String? userId);
  Future<int> getLastServerSeq();
  Future<void> setLastServerSeq(int seq);
  Future<List<SyncRecord>> readAllRecords();
  Future<SyncRecord?> getRecord(PersonalEntityType entityType, String localPk);
  Future<void> applyRemoteRecord(SyncRecord record);
  Future<void> wipePersonalDataForAccountSwitch();
}

abstract interface class OutboxStore {
  Future<List<OutboxMutation>> pendingMutations();
  Future<void> enqueue(OutboxMutation mutation);
  Future<void> markAcked(String mutationId);
  Future<void> markFailedAttempt(String mutationId);
  Future<void> clearAll();
}
