import 'dart:async';

import 'package:budget/social/sync/outbox_store.dart';
import 'package:budget/social/sync/personal_sync_engine.dart';
import 'package:budget/social/sync/sync_interfaces.dart';
import 'package:flutter_test/flutter_test.dart';

class _FakeAuthClient implements AuthClient {
  _FakeAuthClient(this._userId);

  String? _userId;

  set userId(String? value) => _userId = value;

  @override
  String? get currentUserId => _userId;

  @override
  bool get isSignedIn => _userId != null;
}

class _FakeClock implements Clock {
  _FakeClock(this.current);

  DateTime current;

  @override
  DateTime nowUtc() => current;
}

class _FakeServerState {
  int nextSeq = 1;
  final Map<String, Map<String, SyncRecord>> byUser = {};
  final Map<String, Map<String, SyncPushResult>> idempotencyCache = {};

  Map<String, SyncRecord> _userBucket(String userId) =>
      byUser.putIfAbsent(userId, () => {});

  static String _key(PersonalEntityType type, String localPk) =>
      '${type.name}:$localPk';

  SyncRecord seedRecord({
    required String userId,
    required PersonalEntityType entityType,
    required String localPk,
    required Map<String, Object?> payload,
    DateTime? updatedAt,
    DateTime? deletedAt,
    String? remoteId,
  }) {
    final seq = nextSeq++;
    final bucket = _userBucket(userId);
    final key = _key(entityType, localPk);
    final existing = bucket[key];
    final record = SyncRecord(
      entityType: entityType,
      localPk: localPk,
      remoteId: remoteId ?? existing?.remoteId ?? 'srv-$userId-${entityType.name}-$localPk',
      version: (existing?.version ?? 0) + 1,
      serverSeq: seq,
      updatedAt: updatedAt ?? DateTime.utc(2026, 1, 1, 0, 0, seq),
      deletedAt: deletedAt,
      payload: Map<String, Object?>.from(payload),
    );
    bucket[key] = record;
    return record;
  }
}

class _FakeRemoteDataSource implements PersonalSyncDataSource {
  _FakeRemoteDataSource(this.server);

  final _FakeServerState server;
  final List<String> callLog = [];
  Completer<void>? pullGate;
  bool failNextPush = false;

  @override
  Future<SyncPullBatch> pullChanges({
    required String userId,
    required int sinceServerSeq,
    int limit = 200,
  }) async {
    callLog.add('pull:$userId:$sinceServerSeq');
    if (pullGate != null) {
      await pullGate!.future;
    }
    final all = (server.byUser[userId]?.values ?? const <SyncRecord>[])
        .where((r) => r.serverSeq > sinceServerSeq)
        .toList()
      ..sort((a, b) => a.serverSeq.compareTo(b.serverSeq));
    final page = all.take(limit).toList();
    final maxSeq = page.isEmpty ? sinceServerSeq : page.last.serverSeq;
    return SyncPullBatch(
      records: page,
      maxServerSeq: maxSeq,
      hasMore: all.length > page.length,
    );
  }

  @override
  Future<SyncPushResult> pushMutation({
    required String userId,
    required OutboxMutation mutation,
  }) async {
    callLog.add(
      'push:$userId:${mutation.entityType.name}:${mutation.localPk}:${mutation.isDelete ? 'delete' : 'upsert'}',
    );
    if (failNextPush) {
      failNextPush = false;
      return const SyncPushResult(
        status: SyncPushStatus.rejected,
        errorMessage: 'simulated network failure',
      );
    }

    final idemBucket =
        server.idempotencyCache.putIfAbsent(userId, () => {});
    final cached = idemBucket[mutation.idempotencyKey];
    if (cached != null) return cached;

    final bucket = server._userBucket(userId);
    final key = _FakeServerState._key(mutation.entityType, mutation.localPk);
    final existing = bucket[key];

    // If server has a newer version or already tombstoned cleanly beyond baseVersion -> conflict!
    if (existing != null &&
        (existing.version > mutation.baseVersion ||
            (existing.deletedAt != null && !mutation.isDelete))) {
      final result = SyncPushResult(
        status: SyncPushStatus.conflict,
        authoritativeRecord: existing,
        errorMessage: 'version conflict or tombstone precedence',
      );
      idemBucket[mutation.idempotencyKey] = result;
      return result;
    }

    final seq = server.nextSeq++;
    final saved = SyncRecord(
      entityType: mutation.entityType,
      localPk: mutation.localPk,
      remoteId: existing?.remoteId ??
          'srv-$userId-${mutation.entityType.name}-${mutation.localPk}',
      version: (existing?.version ?? 0) + 1,
      serverSeq: seq,
      idempotencyKey: mutation.idempotencyKey,
      updatedAt: DateTime.utc(2026, 1, 1, 0, 0, seq),
      deletedAt: mutation.isDelete ? DateTime.utc(2026, 1, 1, 0, 0, seq) : null,
      payload: Map<String, Object?>.from(mutation.payload),
    );
    bucket[key] = saved;
    final result = SyncPushResult(
      status: SyncPushStatus.applied,
      authoritativeRecord: saved,
    );
    idemBucket[mutation.idempotencyKey] = result;
    return result;
  }
}

class _InMemoryLocalLedger implements LocalLedgerBridge {
  String? boundUserId;
  int lastServerSeq = 0;
  int wipeCount = 0;
  final Map<String, SyncRecord> rows = {};

  static String _key(PersonalEntityType type, String localPk) =>
      '${type.name}:$localPk';

  @override
  Future<void> applyRemoteRecord(SyncRecord record) async {
    final key = _key(record.entityType, record.localPk);
    final existing = rows[key];
    // Preserve any local-only metadata keys omitted on remote payloads (no insertOrReplace wipe)
    final mergedPayload = <String, Object?>{
      if (existing != null) ...existing.payload,
      ...record.payload,
    };
    rows[key] = SyncRecord(
      entityType: record.entityType,
      localPk: record.localPk,
      remoteId: record.remoteId ?? existing?.remoteId,
      version: record.version,
      serverSeq: record.serverSeq,
      idempotencyKey: record.idempotencyKey ?? existing?.idempotencyKey,
      updatedAt: record.updatedAt,
      deletedAt: record.deletedAt,
      payload: mergedPayload,
    );
  }

  @override
  Future<String?> getBoundUserId() async => boundUserId;

  @override
  Future<int> getLastServerSeq() async => lastServerSeq;

  @override
  Future<SyncRecord?> getRecord(
    PersonalEntityType entityType,
    String localPk,
  ) async =>
      rows[_key(entityType, localPk)];

  @override
  Future<List<SyncRecord>> readAllRecords() async => rows.values.toList();

  @override
  Future<void> setBoundUserId(String? userId) async {
    boundUserId = userId;
  }

  @override
  Future<void> setLastServerSeq(int seq) async {
    lastServerSeq = seq;
  }

  @override
  Future<void> wipePersonalDataForAccountSwitch() async {
    wipeCount++;
    rows.clear();
    lastServerSeq = 0;
  }
}

void main() {
  group('PersonalSyncEngine', () {
    test('pulls remote deltas before pushing local outbox mutations using server_seq',
        () async {
      final server = _FakeServerState();
      server.seedRecord(
        userId: 'user-a',
        entityType: PersonalEntityType.wallet,
        localPk: 'w-remote',
        payload: {'name': 'Bank', 'amount_minor': 50000, 'currency': 'USD'},
      );
      server.seedRecord(
        userId: 'user-a',
        entityType: PersonalEntityType.transaction,
        localPk: 'tx-remote',
        payload: {
          'wallet_local_pk': 'w-remote',
          'title': 'Paycheck',
          'amount_minor': 50000,
          'currency': 'USD',
        },
      );

      final auth = _FakeAuthClient('user-a');
      final remote = _FakeRemoteDataSource(server);
      final ledger = _InMemoryLocalLedger();
      final outbox = InMemoryOutboxStore();
      final clock = _FakeClock(DateTime.utc(2026, 2, 1));

      await outbox.enqueue(
        OutboxMutation(
          mutationId: 'm-1',
          entityType: PersonalEntityType.wallet,
          localPk: 'w-local',
          idempotencyKey: 'idem-w-local',
          baseVersion: 0,
          isDelete: false,
          payload: {'name': 'Cash', 'amount_minor': 1250, 'currency': 'USD'},
          queuedAt: clock.nowUtc(),
        ),
      );

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: clock,
      );

      final outcome = await engine.syncNow();
      expect(outcome.status, SyncStatus.succeeded);
      expect(outcome.pulledCount, 2);
      expect(outcome.pushedCount, 1);

      final firstPullIdx =
          remote.callLog.indexWhere((e) => e.startsWith('pull:'));
      final firstPushIdx =
          remote.callLog.indexWhere((e) => e.startsWith('push:'));
      expect(firstPullIdx, isNonNegative);
      expect(firstPushIdx, greaterThan(firstPullIdx));

      expect(await ledger.getLastServerSeq(), 3);
      expect(
        (await ledger.getRecord(PersonalEntityType.wallet, 'w-local'))?.version,
        1,
      );
      expect(await outbox.pendingMutations(), isEmpty);
    });

    test('preserves local-only metadata instead of wiping fields like insertOrReplace',
        () async {
      final server = _FakeServerState();
      final auth = _FakeAuthClient('user-a');
      final remote = _FakeRemoteDataSource(server);
      final ledger = _InMemoryLocalLedger();
      final outbox = InMemoryOutboxStore();
      final clock = _FakeClock(DateTime.utc(2026, 2, 1));

      await ledger.applyRemoteRecord(
        SyncRecord(
          entityType: PersonalEntityType.transaction,
          localPk: 'tx-1',
          version: 1,
          serverSeq: 1,
          updatedAt: DateTime.utc(2026, 1, 1),
          payload: {
            'title': 'Lunch',
            'amount_minor': -1500,
            'currency': 'USD',
            'local_device_tag': 'keep-me',
          },
        ),
      );
      await ledger.setLastServerSeq(1);

      server.seedRecord(
        userId: 'user-a',
        entityType: PersonalEntityType.transaction,
        localPk: 'tx-1',
        payload: {'title': 'Lunch Updated', 'amount_minor': -1600, 'currency': 'USD'},
      );
      // Seed second time so version=2, serverSeq=2
      final latestRemote = server.seedRecord(
        userId: 'user-a',
        entityType: PersonalEntityType.transaction,
        localPk: 'tx-1',
        payload: {'title': 'Lunch Final', 'amount_minor': -1700, 'currency': 'USD'},
      );

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: clock,
      );

      await engine.syncNow();
      final stored =
          await ledger.getRecord(PersonalEntityType.transaction, 'tx-1');
      expect(stored?.version, latestRemote.version);
      expect(stored?.payload['title'], 'Lunch Final');
      expect(stored?.payload['amount_minor'], -1700);
      expect(stored?.payload['local_device_tag'], 'keep-me');
    });

    test('delete tombstones are never resurrected even when another client has a skewed clock in the future',
        () async {
      final server = _FakeServerState();
      // Device B created tx-del (v1) then deleted it (v2) with normal timestamp
      server.seedRecord(
        userId: 'user-a',
        entityType: PersonalEntityType.transaction,
        localPk: 'tx-del',
        payload: {'title': 'Coffee', 'amount_minor': -450, 'currency': 'USD'},
        updatedAt: DateTime.utc(2026, 2, 1, 10),
      );
      final tombstone = server.seedRecord(
        userId: 'user-a',
        entityType: PersonalEntityType.transaction,
        localPk: 'tx-del',
        payload: {'title': 'Coffee', 'amount_minor': -450, 'currency': 'USD'},
        updatedAt: DateTime.utc(2026, 2, 1, 10, 5),
        deletedAt: DateTime.utc(2026, 2, 1, 10, 5),
      );

      // Device A has clock skewed 48 hours into the FUTURE and still holds a stale v1 edit
      final skewedClock = _FakeClock(DateTime.utc(2026, 2, 3, 12));
      final auth = _FakeAuthClient('user-a');
      final remote = _FakeRemoteDataSource(server);
      final ledger = _InMemoryLocalLedger();
      await ledger.applyRemoteRecord(
        SyncRecord(
          entityType: PersonalEntityType.transaction,
          localPk: 'tx-del',
          version: 1,
          serverSeq: 1,
          updatedAt: skewedClock.nowUtc(),
          payload: {'title': 'Stale Future Edit', 'amount_minor': -499, 'currency': 'USD'},
        ),
      );
      await ledger.setLastServerSeq(1);

      final outbox = InMemoryOutboxStore();
      await outbox.enqueue(
        OutboxMutation(
          mutationId: 'm-stale',
          entityType: PersonalEntityType.transaction,
          localPk: 'tx-del',
          idempotencyKey: 'idem-stale',
          baseVersion: 1,
          isDelete: false,
          payload: {'title': 'Stale Future Edit', 'amount_minor': -499, 'currency': 'USD'},
          queuedAt: skewedClock.nowUtc(),
        ),
      );

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: skewedClock,
      );

      final outcome = await engine.syncNow();
      expect(outcome.status, SyncStatus.succeeded);

      final localAfter =
          await ledger.getRecord(PersonalEntityType.transaction, 'tx-del');
      expect(localAfter?.deletedAt, isNotNull);
      expect(localAfter?.version, tombstone.version);
      expect(
        server.byUser['user-a']!['transaction:tx-del']!.deletedAt,
        isNotNull,
      );
      expect(await outbox.pendingMutations(), isEmpty);
    });

    test('single-flight mutex prevents overlapping syncNow executions', () async {
      final server = _FakeServerState();
      final auth = _FakeAuthClient('user-a');
      final remote = _FakeRemoteDataSource(server);
      remote.pullGate = Completer<void>();
      final ledger = _InMemoryLocalLedger();
      final outbox = InMemoryOutboxStore();

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: _FakeClock(DateTime.utc(2026, 2, 1)),
      );

      final firstFuture = engine.syncNow();
      final secondOutcome = await engine.syncNow();
      expect(secondOutcome.status, SyncStatus.skippedInFlight);
      expect(engine.isSyncing, isTrue);

      remote.pullGate!.complete();
      final firstOutcome = await firstFuture;
      expect(firstOutcome.status, SyncStatus.succeeded);
      expect(engine.isSyncing, isFalse);
      expect(remote.callLog.where((e) => e.startsWith('pull:')).length, 1);
    });

    test('strict per-user isolation wipes user A local ledger on switch to user B (zero leaked rows)',
        () async {
      final server = _FakeServerState();
      server.seedRecord(
        userId: 'user-b',
        entityType: PersonalEntityType.wallet,
        localPk: 'w-b',
        payload: {'name': 'User B Vault', 'amount_minor': 9900, 'currency': 'EUR'},
      );

      final auth = _FakeAuthClient('user-a');
      final remote = _FakeRemoteDataSource(server);
      final ledger = _InMemoryLocalLedger();
      final outbox = InMemoryOutboxStore();
      final clock = _FakeClock(DateTime.utc(2026, 2, 1));

      await ledger.setBoundUserId('user-a');
      await ledger.applyRemoteRecord(
        SyncRecord(
          entityType: PersonalEntityType.transaction,
          localPk: 'tx-secret-a',
          version: 1,
          serverSeq: 42,
          updatedAt: clock.nowUtc(),
          payload: {'title': 'User A Secret Salary', 'amount_minor': 800000, 'currency': 'USD'},
        ),
      );
      await ledger.setLastServerSeq(42);
      await outbox.enqueue(
        OutboxMutation(
          mutationId: 'm-a',
          entityType: PersonalEntityType.wallet,
          localPk: 'w-secret-a',
          idempotencyKey: 'idem-a',
          baseVersion: 0,
          isDelete: false,
          payload: {'name': 'User A Wallet', 'amount_minor': 100, 'currency': 'USD'},
          queuedAt: clock.nowUtc(),
        ),
      );

      // Switch account to user B
      auth.userId = 'user-b';

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: clock,
        confirmAccountSwitch: ({
          required String previousUserId,
          required String nextUserId,
        }) async {
          expect(previousUserId, 'user-a');
          expect(nextUserId, 'user-b');
          return true;
        },
      );

      final outcome = await engine.syncNow();
      expect(outcome.status, SyncStatus.succeeded);
      expect(ledger.wipeCount, 1);

      final remaining = await ledger.readAllRecords();
      expect(
        remaining.where((r) => r.localPk.contains('secret-a')),
        isEmpty,
      );
      expect(
        remaining.map((r) => r.localPk).toList(),
        ['w-b'],
      );
      expect(server.byUser['user-b']!.keys, ['wallet:w-b']);
    });

    test('aborts cleanly without leaking rows if user declines account switch wipe',
        () async {
      final server = _FakeServerState();
      final auth = _FakeAuthClient('user-b');
      final remote = _FakeRemoteDataSource(server);
      final ledger = _InMemoryLocalLedger();
      final outbox = InMemoryOutboxStore();
      await ledger.setBoundUserId('user-a');
      await outbox.enqueue(
        OutboxMutation(
          mutationId: 'm-a',
          entityType: PersonalEntityType.wallet,
          localPk: 'w-secret-a',
          idempotencyKey: 'idem-a',
          baseVersion: 0,
          isDelete: false,
          payload: {'name': 'Secret A', 'amount_minor': 100, 'currency': 'USD'},
          queuedAt: DateTime.utc(2026, 2, 1),
        ),
      );

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: _FakeClock(DateTime.utc(2026, 2, 1)),
        confirmAccountSwitch: ({
          required String previousUserId,
          required String nextUserId,
        }) async =>
            false,
      );

      final outcome = await engine.syncNow();
      expect(outcome.status, SyncStatus.abortedAccountMismatch);
      expect(remote.callLog, isEmpty);
      expect(ledger.wipeCount, 0);
    });

    test('retains failed outbox mutation on transient server rejection for retry',
        () async {
      final server = _FakeServerState();
      final auth = _FakeAuthClient('user-a');
      final remote = _FakeRemoteDataSource(server)..failNextPush = true;
      final ledger = _InMemoryLocalLedger();
      final outbox = InMemoryOutboxStore();

      await outbox.enqueue(
        OutboxMutation(
          mutationId: 'm-retry',
          entityType: PersonalEntityType.category,
          localPk: 'cat-1',
          idempotencyKey: 'idem-cat-1',
          baseVersion: 0,
          isDelete: false,
          payload: {'name': 'Food'},
          queuedAt: DateTime.utc(2026, 2, 1),
        ),
      );

      final engine = PersonalSyncEngine(
        authClient: auth,
        dataSource: remote,
        ledgerBridge: ledger,
        outboxStore: outbox,
        clock: _FakeClock(DateTime.utc(2026, 2, 1)),
      );

      final firstRun = await engine.syncNow();
      expect(firstRun.failedPushCount, 1);
      final pending = await outbox.pendingMutations();
      expect(pending.length, 1);
      expect(pending.single.retryCount, 1);

      final secondRun = await engine.syncNow();
      expect(secondRun.status, SyncStatus.succeeded);
      expect(secondRun.pushedCount, 1);
      expect(await outbox.pendingMutations(), isEmpty);
    });
  });
}
