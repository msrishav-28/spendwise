import 'package:budget/social/sync/sync_interfaces.dart';

/// Incremental personal-ledger sync engine backed by monotonic Postgres `server_seq`
/// cursors, optimistic `version` locking, and `deleted_at` tombstones.
class PersonalSyncEngine {
  PersonalSyncEngine({
    required this.authClient,
    required this.dataSource,
    required this.ledgerBridge,
    required this.outboxStore,
    required this.clock,
    this.confirmAccountSwitch,
    this.pullPageSize = 200,
    this.maxPullPagesPerRun = 50,
  });

  final AuthClient authClient;
  final PersonalSyncDataSource dataSource;
  final LocalLedgerBridge ledgerBridge;
  final OutboxStore outboxStore;
  final Clock clock;
  final ConfirmAccountSwitch? confirmAccountSwitch;
  final int pullPageSize;
  final int maxPullPagesPerRun;

  bool _isSyncing = false;
  bool get isSyncing => _isSyncing;

  static const Map<PersonalEntityType, int> _upsertOrder = {
    PersonalEntityType.wallet: 0,
    PersonalEntityType.category: 1,
    PersonalEntityType.budget: 2,
    PersonalEntityType.objective: 3,
    PersonalEntityType.categoryBudgetLimit: 4,
    PersonalEntityType.associatedTitle: 5,
    PersonalEntityType.transaction: 6,
  };

  /// Runs one pull-before-push sync cycle under a single-flight mutex.
  Future<SyncOutcome> syncNow() async {
    final String? userId = authClient.currentUserId;
    if (!authClient.isSignedIn || userId == null) {
      return const SyncOutcome(status: SyncStatus.skippedSignedOut);
    }
    if (_isSyncing) {
      return const SyncOutcome(status: SyncStatus.skippedInFlight);
    }

    _isSyncing = true;
    try {
      final bool prepared = await _ensureAccountIsolation(userId);
      if (!prepared) {
        return const SyncOutcome(status: SyncStatus.abortedAccountMismatch);
      }

      final _PullSummary pullSummary = await _pullAllDeltas(userId);
      final _PushSummary pushSummary = await _pushPendingOutbox(
        userId: userId,
        currentCursor: pullSummary.cursor,
      );

      final int finalCursor = pushSummary.highestServerSeq > pullSummary.cursor
          ? pushSummary.highestServerSeq
          : pullSummary.cursor;
      if (finalCursor > pullSummary.cursor) {
        await ledgerBridge.setLastServerSeq(finalCursor);
      }

      return SyncOutcome(
        status: SyncStatus.succeeded,
        pulledCount: pullSummary.pulledCount,
        pushedCount: pushSummary.pushedCount,
        conflictsResolved:
            pullSummary.conflictsResolved + pushSummary.conflictsResolved,
        failedPushCount: pushSummary.failedCount,
        lastServerSeq: finalCursor,
      );
    } finally {
      _isSyncing = false;
    }
  }

  Future<bool> _ensureAccountIsolation(String activeUserId) async {
    final String? boundUserId = await ledgerBridge.getBoundUserId();
    if (boundUserId == null) {
      await ledgerBridge.setBoundUserId(activeUserId);
      return true;
    }
    if (boundUserId == activeUserId) {
      return true;
    }

    final bool confirmed = await (confirmAccountSwitch?.call(
          previousUserId: boundUserId,
          nextUserId: activeUserId,
        ) ??
        Future<bool>.value(true));
    if (!confirmed) {
      return false;
    }

    await ledgerBridge.wipePersonalDataForAccountSwitch();
    await outboxStore.clearAll();
    await ledgerBridge.setLastServerSeq(0);
    await ledgerBridge.setBoundUserId(activeUserId);
    return true;
  }

  Future<_PullSummary> _pullAllDeltas(String userId) async {
    int cursor = await ledgerBridge.getLastServerSeq();
    int pulledCount = 0;
    int conflictsResolved = 0;

    for (int page = 0; page < maxPullPagesPerRun; page++) {
      final SyncPullBatch batch = await dataSource.pullChanges(
        userId: userId,
        sinceServerSeq: cursor,
        limit: pullPageSize,
      );
      if (batch.records.isEmpty) {
        break;
      }

      final List<SyncRecord> ordered = List<SyncRecord>.of(batch.records)
        ..sort((a, b) => a.serverSeq.compareTo(b.serverSeq));
      final List<OutboxMutation> pending = await outboxStore.pendingMutations();

      for (final SyncRecord remote in ordered) {
        final bool resolvedStaleLocal = await _reconcileRemoteWithLocal(
          remote: remote,
          pending: pending,
        );
        if (resolvedStaleLocal) {
          conflictsResolved++;
        }
        pulledCount++;
      }

      final int nextCursor = batch.maxServerSeq > ordered.last.serverSeq
          ? batch.maxServerSeq
          : ordered.last.serverSeq;
      if (nextCursor > cursor) {
        cursor = nextCursor;
        await ledgerBridge.setLastServerSeq(cursor);
      }

      if (!batch.hasMore) {
        break;
      }
    }

    return _PullSummary(
      cursor: cursor,
      pulledCount: pulledCount,
      conflictsResolved: conflictsResolved,
    );
  }

  Future<bool> _reconcileRemoteWithLocal({
    required SyncRecord remote,
    required List<OutboxMutation> pending,
  }) async {
    final OutboxMutation? matchingPending = _findPending(
      pending,
      remote.entityType,
      remote.localPk,
    );

    // Server changes are ordered strictly by monotonic version / server_seq,
    // never device wall clocks (`clock.nowUtc()`). Tombstones from the server
    // win against stale non-delete edits targeting older base versions.
    if (remote.isDeleted) {
      await ledgerBridge.applyRemoteRecord(remote);
      if (matchingPending != null &&
          !matchingPending.isDelete &&
          remote.version > matchingPending.baseVersion) {
        await outboxStore.markAcked(matchingPending.mutationId);
        return true;
      }
      return false;
    }

    if (matchingPending != null) {
      if (remote.version > matchingPending.baseVersion) {
        // Authoritative newer server revision wins; clear superseded pending edit.
        await ledgerBridge.applyRemoteRecord(remote);
        await outboxStore.markAcked(matchingPending.mutationId);
        return true;
      }
      // Keep matchingPending in outbox so push reconciles against server version.
      await ledgerBridge.applyRemoteRecord(remote);
      return false;
    }

    await ledgerBridge.applyRemoteRecord(remote);
    return false;
  }

  Future<_PushSummary> _pushPendingOutbox({
    required String userId,
    required int currentCursor,
  }) async {
    final List<OutboxMutation> ordered =
        List<OutboxMutation>.of(await outboxStore.pendingMutations())
          ..sort(_compareOutboxPriority);

    int pushedCount = 0;
    int conflictsResolved = 0;
    int failedCount = 0;
    int highestSeq = currentCursor;

    for (final OutboxMutation mutation in ordered) {
      final SyncPushResult result = await dataSource.pushMutation(
        userId: userId,
        mutation: mutation,
      );

      switch (result.status) {
        case SyncPushStatus.applied:
          final SyncRecord? authRecord = result.authoritativeRecord;
          if (authRecord != null) {
            await ledgerBridge.applyRemoteRecord(authRecord);
            if (authRecord.serverSeq > highestSeq) {
              highestSeq = authRecord.serverSeq;
            }
          }
          await outboxStore.markAcked(mutation.mutationId);
          pushedCount++;
        case SyncPushStatus.conflict:
          final SyncRecord? authRecord = result.authoritativeRecord;
          if (authRecord != null) {
            await ledgerBridge.applyRemoteRecord(authRecord);
            if (authRecord.serverSeq > highestSeq) {
              highestSeq = authRecord.serverSeq;
            }
          }
          await outboxStore.markAcked(mutation.mutationId);
          conflictsResolved++;
        case SyncPushStatus.rejected:
          await outboxStore.markFailedAttempt(mutation.mutationId);
          failedCount++;
      }
    }

    return _PushSummary(
      pushedCount: pushedCount,
      conflictsResolved: conflictsResolved,
      failedCount: failedCount,
      highestServerSeq: highestSeq,
    );
  }

  static int _compareOutboxPriority(OutboxMutation a, OutboxMutation b) {
    if (a.isDelete != b.isDelete) {
      // Push upserts (including parent rows) before child/parent deletes, or vice-versa cleanly.
      return a.isDelete ? 1 : -1;
    }
    final int rankA = _upsertOrder[a.entityType] ?? 99;
    final int rankB = _upsertOrder[b.entityType] ?? 99;
    final int cmp = a.isDelete ? rankB.compareTo(rankA) : rankA.compareTo(rankB);
    if (cmp != 0) return cmp;
    return a.queuedAt.compareTo(b.queuedAt);
  }

  static OutboxMutation? _findPending(
    List<OutboxMutation> pending,
    PersonalEntityType entityType,
    String localPk,
  ) {
    for (final OutboxMutation m in pending) {
      if (m.entityType == entityType && m.localPk == localPk) {
        return m;
      }
    }
    return null;
  }
}

class _PullSummary {
  const _PullSummary({
    required this.cursor,
    required this.pulledCount,
    required this.conflictsResolved,
  });

  final int cursor;
  final int pulledCount;
  final int conflictsResolved;
}

class _PushSummary {
  const _PushSummary({
    required this.pushedCount,
    required this.conflictsResolved,
    required this.failedCount,
    required this.highestServerSeq,
  });

  final int pushedCount;
  final int conflictsResolved;
  final int failedCount;
  final int highestServerSeq;
}
