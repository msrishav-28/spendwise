import 'dart:convert';

import 'package:budget/database/tables.dart';
import 'package:budget/functions/currency_math.dart';
import 'package:budget/social/sync/personal_sync_engine.dart';
import 'package:budget/social/sync/sync_interfaces.dart';
import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient, PostgrestException;
import 'package:uuid/uuid.dart';

typedef _Type = PersonalEntityType;
typedef _Json = Map<String, dynamic>;

const _prefix = 'personalSync.v1.';
const _outboxKey = '${_prefix}outbox';

// SharedPreferences updates its in-memory cache before the platform confirms
// persistence. Never advance a sync checkpoint on a failed write.
Future<void> _save(SharedPreferences prefs, String key, Object? value) async {
  try {
    final ok = value == null ? await prefs.remove(key) : await prefs.setString(key, jsonEncode(value));
    if (!ok) throw StateError('Could not persist personal sync state.');
  } catch (_) {
    await prefs.reload();
    rethrow;
  }
}

class SharedPrefsOutboxStore implements OutboxStore {
  SharedPrefsOutboxStore(this.prefs);
  final SharedPreferences prefs;

  Map<String,dynamic> _read() => jsonDecode(prefs.getString(_outboxKey) ?? '{}') as _Json;

  @override
  Future<List<OutboxMutation>> pendingMutations() async => [
    for (final row in _read().values.cast<_Json>())
      OutboxMutation(
        mutationId: row['id'], entityType: _Type.values.byName(row['type']),
        localPk: row['pk'], idempotencyKey: row['key'], baseVersion: row['version'],
        isDelete: row['delete'], payload: row['payload'],
        queuedAt: DateTime.parse(row['time']), retryCount: row['retries'],
      )
  ];

  @override
  Future<void> enqueue(OutboxMutation mutation) => _enqueueAll([mutation]);

  Future<void> _enqueueAll(Iterable<OutboxMutation> mutations) async {
    final rows = _read();
    for (final m in mutations) {
      rows['${m.entityType.name}:${m.localPk}'] = {
        'id': m.mutationId, 'type': m.entityType.name, 'pk': m.localPk,
        'key': m.idempotencyKey, 'version': m.baseVersion, 'delete': m.isDelete,
        'payload': m.payload, 'time': m.queuedAt.toUtc().toIso8601String(), 'retries': m.retryCount,
      };
    }
    await _save(prefs,_outboxKey,rows);
  }

  @override
  Future<void> clearAll() => _save(prefs,_outboxKey,null);

  @override
  Future<void> markAcked(String mutationId) async {
    final rows = _read()..removeWhere((_,row) => row['id']==mutationId);
    await _save(prefs,_outboxKey,rows);
  }

  @override
  Future<void> markFailedAttempt(String mutationId) async {
    final rows = _read();
    for (final row in rows.values) {
      if (row['id']==mutationId) {
        row['retries']++;
        await _save(prefs,_outboxKey,rows);
        return;
      }
    }
  }
}

const _tables = {
  _Type.wallet: 'personal_wallets',
  _Type.category: 'personal_categories',
  _Type.transaction: 'personal_transactions',
  _Type.budget: 'personal_budgets',
  _Type.categoryBudgetLimit: 'personal_category_budget_limits',
  _Type.associatedTitle: 'personal_associated_titles',
  _Type.objective: 'personal_objectives',
};

const _parents = {
  _Type.transaction: {'wallet': _Type.wallet, 'category': _Type.category},
  _Type.categoryBudgetLimit: {'budget': _Type.budget, 'category': _Type.category},
  _Type.associatedTitle: {'category': _Type.category},
};

String _currency(Object? value) {
  if (value is! String) throw const FormatException('Missing currency');
  final code = value.trim().toUpperCase();
  CurrencyMath.exponentFor(code);
  return code;
}

int _minor(Object? amount, String code) {
  if (amount is! num || !amount.isFinite) throw const FormatException('Invalid amount');
  final decimal = amount.toString().replaceFirst(RegExp(r'\.0$'), '');
  return CurrencyMath.tryDecimalToMinor(decimal, code) ?? (throw const FormatException('Invalid precision'));
}

double _major(int minor, String code) {
  final exponent = CurrencyMath.exponentFor(code);
  final digits = minor.toString().replaceFirst('-', '').padLeft(exponent + 1, '0');
  final split = digits.length - exponent;
  final amount = double.parse('${minor < 0 ? '-' : ''}${digits.substring(0,split)}.${digits.substring(split)}');
  if (_minor(amount,code) != minor) throw const FormatException('Amount exceeds local precision');
  return amount;
}

class SupabasePersonalSyncDataSource implements PersonalSyncDataSource {
  SupabasePersonalSyncDataSource(this.client, {this.ledger});
  final SupabaseClient client;
  final DriftLocalLedgerBridge? ledger;
  // Cache only identifiers, scoped to the user and current pull page.
  final _references = <(String,_Type,String),(String,String?)>{};

  @override
  Future<SyncPullBatch> pullChanges({required String userId, required int sinceServerSeq, int limit=200}) async {
    _references.clear();
    if (limit < 1) throw ArgumentError.value(limit,'limit');
    final pages = await Future.wait(_tables.entries.map((entry) async {
      final rows = await client.from(entry.value).select().eq('user_id',userId)
          .gt('server_seq',sinceServerSeq).order('server_seq',ascending:true).limit(limit);
      return rows.map((row)=>(entry.key,row)).toList();
    }));
    final sorted = pages.expand((page)=>page).toList()
      ..sort((a,b)=>(a.$2['server_seq'] as int).compareTo(b.$2['server_seq'] as int));
    final records = <SyncRecord>[];
    for (final (type,row) in sorted.take(limit)) {
      records.add(await _decode(userId,type,row));
    }
    final cursor = records.isEmpty ? sinceServerSeq : records.last.serverSeq;
    // A full table page may have another row. An extra empty page is safe.
    final more = sorted.length > limit || pages.any((page)=>page.length==limit);
    ledger?._pullWatermark = cursor;
    return SyncPullBatch(records:records,maxServerSeq:cursor,hasMore:more);
  }

  Future<SyncRecord> _decode(String userId, _Type type, _Json row) async {
    final deleted = row['deleted_at'] as String?;
    final payload = <String, dynamic>{};
    if (deleted == null) {
      for (final key in [
        'name',
        'title',
        'currency',
        'occurred_at',
        'starts_on',
        'ends_on',
        'due_on',
      ]) {
        if (row.containsKey(key) && row[key] != null) payload[key] = row[key];
      }
      if (row['amount_minor'] != null) {
        payload['amount'] =
            _major(row['amount_minor'] as int, _currency(row['currency']));
      }
      for (final parent in (_parents[type] ?? const <String, _Type>{}).entries) {
        final id = row['${parent.key}_id'] as String?;
        if (id == null) continue;
        // A parent edited after its child can land in a later server_seq page.
        final key = (userId, parent.value, id);
        var reference = _references[key];
        if (reference == null) {
          final parentRow = await client
              .from(_tables[parent.value]!)
              .select()
              .eq('user_id', userId)
              .eq('id', id)
              .single();
          final localPk = parentRow['local_pk'] as String;
          final missing =
              ledger != null && await ledger!.getRecord(parent.value, localPk) == null;
          if (missing) {
            final decoded = await _decode(userId, parent.value, parentRow);
            if (!decoded.isDeleted) await ledger!.applyRemoteRecord(decoded);
          }
          reference = (localPk, null);
          _references[key] = reference;
        }
        payload['${parent.key}_fk'] = reference.$1;
      }
    }
    if (deleted == null &&
        (type == _Type.wallet || type == _Type.category || type == _Type.budget)) {
      _references[(userId, type, row['id'] as String)] =
          (row['local_pk'] as String, null);
    }
    return SyncRecord(
        entityType: type,
        localPk: row['local_pk'],
        remoteId: row['id'],
        version: row['version'],
        serverSeq: row['server_seq'],
        updatedAt: DateTime.parse(row['updated_at']),
        idempotencyKey: row['idempotency_key'],
        deletedAt: deleted == null ? null : DateTime.parse(deleted),
        payload: payload);
  }

  Future<_Json> _encode(String userId, OutboxMutation mutation) async {
    final type = mutation.entityType;
    final data = mutation.payload;
    final patch = <String, dynamic>{'idempotency_key': mutation.idempotencyKey};

    if (mutation.isDelete) {
      patch['deleted_at'] = mutation.queuedAt.toUtc().toIso8601String();
      return patch;
    }

    switch (type) {
      case _Type.wallet:
        final currency = _currency(data['currency']);
        patch['name'] = data['name'] ?? '';
        patch['currency'] = currency;
        if (data.containsKey('amount')) {
          patch['amount_minor'] = _minor(data['amount'], currency);
        }
      case _Type.category:
        patch['name'] = data['name'] ?? '';
      case _Type.transaction:
        final currency = _currency(data['currency']);
        patch['currency'] = currency;
        patch['amount_minor'] = _minor(data['amount'], currency);
        patch['title'] = data['title'] ?? data['name'] ?? '';
        if (data.containsKey('occurred_at')) {
          patch['occurred_at'] = data['occurred_at'];
        }
      case _Type.budget:
        final currency = _currency(data['currency']);
        patch['name'] = data['name'] ?? '';
        patch['currency'] = currency;
        patch['amount_minor'] = _minor(data['amount'], currency);
        if (data.containsKey('starts_on')) patch['starts_on'] = data['starts_on'];
        if (data.containsKey('ends_on')) patch['ends_on'] = data['ends_on'];
      case _Type.categoryBudgetLimit:
        final currency = _currency(data['currency']);
        patch['currency'] = currency;
        patch['amount_minor'] = _minor(data['amount'], currency);
      case _Type.associatedTitle:
        patch['title'] = data['title'] ?? '';
      case _Type.objective:
        final currency = _currency(data['currency']);
        patch['name'] = data['name'] ?? '';
        patch['currency'] = currency;
        patch['amount_minor'] = _minor(data['amount'], currency);
        if (data['due_on'] != null) patch['due_on'] = data['due_on'];
    }

    for (final parent in (_parents[type] ?? const <String, _Type>{}).entries) {
      final pk = data['${parent.key}_fk'] as String?;
      if (pk == null) {
        if (type == _Type.transaction && parent.key == 'category') continue;
        throw const FormatException('Missing parent');
      }
      final cached = ledger?._metadata(parent.value, pk);
      final id = cached?['remoteId'] ??
          (await client
                  .from(_tables[parent.value]!)
                  .select('id')
                  .eq('user_id', userId)
                  .eq('local_pk', pk)
                  .isFilter('deleted_at', null)
                  .maybeSingle())?['id'];
      if (id == null || cached?['deleted'] == true) {
        throw const FormatException('Missing parent');
      }
      patch['${parent.key}_id'] = id;
      _references[(userId, parent.value, id as String)] = (pk, null);
    }
    return patch;
  }

  @override
  Future<SyncPushResult> pushMutation({required String userId, required OutboxMutation mutation}) async {
    final type=mutation.entityType;
    final table=_tables[type]!;
    final pk=mutation.localPk;
    const rejected=SyncPushResult(status:SyncPushStatus.rejected);
    if (mutation.baseVersion<0) return rejected;
    _Json? saved;
    try {
      final patch = await _encode(userId,mutation);
      if (mutation.baseVersion==0) {
        // A local create followed by a delete has no server row to tombstone.
        if (!mutation.isDelete) {
          saved = await client.from(table).insert({'user_id':userId,'local_pk':pk,...patch}).select().single();
        }
      } else {
        saved = await client.from(table).update(patch).eq('user_id',userId)
          .eq('local_pk',pk).eq('version',mutation.baseVersion).select().maybeSingle();
      }
    } on PostgrestException catch (e) {
      // Some PostgREST versions say "The result contains 0 rows", which
      // the pinned Dart client's maybeSingle() surfaces as an HTTP 406.
      final duplicate = mutation.baseVersion==0 && e.code=='23505';
      final noMatch = mutation.baseVersion>0 && e.code=='406' &&
          e.message.contains('PGRST116') && e.message.contains('0 rows');
      if (!duplicate && !noMatch) rethrow;
    } on CurrencyMathException {
      return rejected;
    } on FormatException {
      return rejected;
    }
    if (saved != null) {
      return SyncPushResult(status:SyncPushStatus.applied,authoritativeRecord:await _decode(userId,type,saved));
    }
    final current = await client.from(table).select().eq('user_id',userId).eq('local_pk',pk).maybeSingle();
    if (current==null) {
      return mutation.isDelete ? const SyncPushResult(status:SyncPushStatus.applied) : rejected;
    }
    return SyncPushResult(status:SyncPushStatus.conflict,authoritativeRecord:await _decode(userId,type,current));
  }
}
const _logTypes = {
  DeleteLogType.TransactionWallet: _Type.wallet,
  DeleteLogType.TransactionCategory: _Type.category,
  DeleteLogType.Transaction: _Type.transaction,
  DeleteLogType.Budget: _Type.budget,
  DeleteLogType.CategoryBudgetLimit: _Type.categoryBudgetLimit,
  DeleteLogType.TransactionAssociatedTitle: _Type.associatedTitle,
  DeleteLogType.Objective: _Type.objective,
};

class DriftLocalLedgerBridge implements LocalLedgerBridge {
  DriftLocalLedgerBridge(this.db, this.prefs);
  final FinanceDatabase db;
  final SharedPreferences prefs;

  // A push acknowledgement can jump over another device's concurrent write.
  // Only a fully pulled page is a safe persistent global cursor.
  int? _pullWatermark;
  final _uploading = <String,OutboxMutation>{};

  String _key(_Type type,String pk) => '${_prefix}row.${type.name}.$pk';
  _Json _metadata(_Type type,String pk) => jsonDecode(prefs.getString(_key(type,pk)) ?? '{}') as _Json;

  @override
  Future<String?> getBoundUserId() async => jsonDecode(prefs.getString('${_prefix}boundUserId') ?? 'null') as String?;
  @override
  Future<void> setBoundUserId(String? userId) => _save(prefs,'${_prefix}boundUserId',userId);
  @override
  Future<int> getLastServerSeq() async => int.parse(prefs.getString('${_prefix}lastServerSeq') ?? '0');
  @override
  Future<void> setLastServerSeq(int seq) => _save(prefs,'${_prefix}lastServerSeq',
    _pullWatermark != null && seq > _pullWatermark! ? _pullWatermark : seq);

  TableInfo _table(_Type type) => <_Type,TableInfo>{
    _Type.wallet: db.wallets,
    _Type.category: db.categories,
    _Type.transaction: db.transactions,
    _Type.budget: db.budgets,
    _Type.categoryBudgetLimit: db.categoryBudgetLimits,
    _Type.associatedTitle: db.associatedTitles,
    _Type.objective: db.objectives,
  }[type]!;

  // Only generated table/column identifiers enter SQL. PKs and timestamps
  // are parameters. Never serialize settings, owner emails or scanner rules.
  Future<List<SyncRecord>> _read(_Type type,{String? pk,int? since}) async {
    final table=_table(type);
    final primary=table.$primaryKey.single.$name;
    final wallet=table.columnsByName.containsKey('wallet_fk');
    final rows=await db.customSelect(
      'SELECT t.* ${wallet ? ", w.currency AS currency" : ""} FROM "${table.actualTableName}" t '
      '${wallet ? "LEFT JOIN wallets w ON w.wallet_pk=t.wallet_fk " : ""}'
      '${pk!=null ? 'WHERE t."$primary"=?' : since!=null ? 'WHERE t.date_time_modified >= ? OR t.date_time_modified IS NULL' : ''}',
      variables:[if(pk!=null) Variable.withString(pk) else if(since!=null) Variable.withInt(since ~/ 1000)],
    ).get();
    return rows.map((row){
      final data=row.data;
      final id=data[primary] as String;
      final meta=_metadata(type,id);
      final payload = <String, dynamic>{
        if (type == _Type.wallet || type == _Type.category || type == _Type.budget || type == _Type.objective)
          'name': data['name'],
        if (type == _Type.associatedTitle) 'title': data['title'],
        if (type == _Type.transaction) 'title': data['name'],
        if (data.containsKey('currency')) 'currency': data['currency'],
        if (type == _Type.transaction && data.containsKey('wallet_fk'))
          'wallet_fk': data['wallet_fk'],
        if ((type == _Type.transaction ||
                type == _Type.categoryBudgetLimit ||
                type == _Type.associatedTitle) &&
            data.containsKey('category_fk'))
          'category_fk': data['category_fk'],
        if (type == _Type.categoryBudgetLimit && data.containsKey('budget_fk'))
          'budget_fk': data['budget_fk'],
        if (data.containsKey('amount'))
          'amount': (data['amount'] as num).isFinite ? data['amount'] : 'invalid',
        if (type == _Type.transaction)
          'occurred_at': row.read<DateTime>('date_created').toUtc().toIso8601String(),
        if (type == _Type.budget) ...{
          'starts_on': row.read<DateTime>('start_date').toIso8601String().split('T').first,
          'ends_on': row.read<DateTime>('end_date').toIso8601String().split('T').first,
        },
      };
      return SyncRecord(entityType:type,localPk:id,remoteId:meta['remoteId'],
        version:meta['version'] ?? 0,serverSeq:meta['seq'] ?? 0,
        updatedAt:row.readNullable<DateTime>('date_time_modified')?.toUtc() ?? DateTime.utc(1970),
        payload:payload);
    }).toList();
  }

  @override
  Future<List<SyncRecord>> readAllRecords() async => [
    for(final type in _Type.values) ...await _read(type),
  ];
  @override
  Future<SyncRecord?> getRecord(PersonalEntityType entityType,String localPk) async =>
      (await _read(entityType,pk:localPk)).firstOrNull;

  String _fingerprint(SyncRecord record) => sha256.convert(utf8.encode(jsonEncode(record.payload))).toString();

  Future<void> seedOutboxFromLocalChanges(OutboxStore store,Clock clock) async {
    final now=clock.nowUtc();
    final since=prefs.getString('${_prefix}lastScannedLocalEditMs');
    final last=since==null ? null : int.parse(since);
    final pending={for(final m in await store.pendingMutations()) _key(m.entityType,m.localPk):m};
    final changes=<OutboxMutation>[];
    void queue(_Type type,String pk,bool deleted,_Json payload) {
      final meta=_metadata(type,pk);
      final prior=pending[_key(type,pk)];
      if(prior!=null && prior.isDelete==deleted && jsonEncode(prior.payload)==jsonEncode(payload)) return;
      final id=const Uuid().v4();
      changes.add(OutboxMutation(mutationId:id,idempotencyKey:id,entityType:type,
        localPk:pk,baseVersion:meta['version'] ?? 0,isDelete:deleted,payload:payload,queuedAt:now));
    }

    await db.transaction(() async {
      for(final type in _Type.values) {
        // SQLite truncates Drift dates to seconds. Include the boundary second
        // and de-duplicate by value, including remote writes and pending retries.
        for(final row in await _read(type,since:last)) {
          final meta=_metadata(type,row.localPk);
          if(meta['digest']==_fingerprint(row) && !pending.containsKey(_key(type,row.localPk))) continue;
          queue(type,row.localPk,false,row.payload);
        }
      }
      final logs=last==null ? await db.getAllDeleteLogs() :
        await db.getAllNewDeleteLogs(DateTime.fromMillisecondsSinceEpoch(last));
      for(final log in logs) {
        final type=_logTypes[log.type];
        if(type==null || _metadata(type,log.entryPk)['deleted']==true) continue;
        // A restored row supersedes a historical delete log.
        if(await getRecord(type,log.entryPk)==null) queue(type,log.entryPk,true,{});
      }
    });
    if(changes.isNotEmpty) {
      if(store is SharedPrefsOutboxStore) {
        await store._enqueueAll(changes);
      } else {
        for(final change in changes) { await store.enqueue(change); }
      }
    }
    _uploading..clear()..addAll(pending);
    for (final change in changes) {
      _uploading[_key(change.entityType,change.localPk)] = change;
    }
    await _save(prefs,'${_prefix}lastScannedLocalEditMs',now.millisecondsSinceEpoch);
  }

  @override
  Future<void> applyRemoteRecord(SyncRecord record) async {
    final type=record.entityType;
    final pk=record.localPk;
    final meta=_metadata(type,pk);
    if ((meta['version'] as int? ?? 0) >= record.version) return;
    final _Json p=record.payload;
    final edited=Value<DateTime?>(record.updatedAt);
    SyncRecord? existing;
    String? digest;

    Future<void> write<T extends Table,D>(TableInfo<T,D> table,GeneratedColumn<String> key,Insertable<D> row) async {
      if(existing==null) await db.into(table).insert(row,mode:InsertMode.insertOrIgnore);
      final count=await (db.update(table)..where((_)=>key.equals(pk))).write(row);
      if(count!=1) throw StateError('Local sync row was rejected.');
    }

    await db.transaction(() async {
      existing=await getRecord(type,pk);
      // A page may have saved another edit while the HTTP request was in
      // flight. Acknowledge the server revision without overwriting that edit.
      final sent=_uploading[_key(type,pk)];
      if (!record.isDeleted && sent!=null && !sent.isDelete &&
          jsonEncode(existing?.payload)!=jsonEncode(sent.payload)) return;
      if(record.isDeleted) {
        final table=_table(type);
        final key=table.$primaryKey.single as GeneratedColumn<String>;
        await (db.delete(table)..where((_)=>key.equals(pk))).go();
        return;
      }
      final order = existing == null ? const Value(0) : const Value<int>.absent();
      final name = Value(p['name'] as String? ?? '');
      final firstWalletPk =
          (await (db.select(db.wallets)..limit(1)).getSingleOrNull())?.walletPk;
      Value<String> wallet() {
        final explicit = p['wallet_fk'] as String?;
        if (explicit != null) return Value(explicit);
        if (existing != null) return const Value<String>.absent();
        return Value(firstWalletPk ?? '0');
      }

      Value<double> amount() {
        final value = p['amount'];
        if (value is! num || !value.isFinite) {
          throw const FormatException('Missing or invalid amount');
        }
        return Value(value.toDouble());
      }

      switch (type) {
        case _Type.wallet:
          final currency = _currency(p['currency']);
          await write(
              db.wallets,
              db.wallets.walletPk,
              WalletsCompanion(
                  walletPk: Value(pk),
                  name: name,
                  order: order,
                  currency: Value(currency.toLowerCase()),
                  decimals: Value(CurrencyMath.exponentFor(currency)),
                  dateTimeModified: edited));
        case _Type.category:
          await write(
              db.categories,
              db.categories.categoryPk,
              CategoriesCompanion(
                  categoryPk: Value(pk),
                  name: name,
                  order: order,
                  dateTimeModified: edited));
        case _Type.budget:
          final startRaw = (p['starts_on'] ?? p['start_date']) as String;
          final endRaw = (p['ends_on'] ?? p['end_date']) as String;
          await write(
              db.budgets,
              db.budgets.budgetPk,
              BudgetsCompanion(
                  budgetPk: Value(pk),
                  name: name,
                  amount: amount(),
                  order: order,
                  walletFk: wallet(),
                  startDate: Value(DateTime.parse(startRaw)),
                  endDate: Value(DateTime.parse(endRaw)),
                  periodLength: existing == null
                      ? const Value(1)
                      : const Value.absent(),
                  dateTimeModified: edited));
        case _Type.categoryBudgetLimit:
          await write(
              db.categoryBudgetLimits,
              db.categoryBudgetLimits.categoryLimitPk,
              CategoryBudgetLimitsCompanion(
                  categoryLimitPk: Value(pk),
                  categoryFk: Value(p['category_fk']),
                  budgetFk: Value(p['budget_fk']),
                  walletFk: wallet(),
                  amount: amount(),
                  dateTimeModified: edited));
        case _Type.transaction:
          await write(
              db.transactions,
              db.transactions.transactionPk,
              TransactionsCompanion(
                  transactionPk: Value(pk),
                  name: Value((p['title'] ?? p['name'] ?? '') as String),
                  note: existing == null
                      ? Value((p['note'] ?? '') as String)
                      : const Value.absent(),
                  walletFk: wallet(),
                  categoryFk: Value((p['category_fk'] ?? '0') as String),
                  amount: amount(),
                  dateTimeModified: edited,
                  income: existing == null
                      ? Value(amount().value > 0)
                      : const Value.absent(),
                  paid: existing == null
                      ? const Value(true)
                      : const Value.absent(),
                  dateCreated: Value(DateTime.parse(p['occurred_at']).toLocal())));
        case _Type.associatedTitle:
          await write(
              db.associatedTitles,
              db.associatedTitles.associatedTitlePk,
              AssociatedTitlesCompanion(
                  associatedTitlePk: Value(pk),
                  categoryFk: Value(p['category_fk']),
                  title: Value(p['title']),
                  order: order,
                  dateTimeModified: edited));
        case _Type.objective:
          await write(
              db.objectives,
              db.objectives.objectivePk,
              ObjectivesCompanion(
                  objectivePk: Value(pk),
                  name: name,
                  amount: amount(),
                  order: order,
                  walletFk: wallet(),
                  dateTimeModified: edited));
      }
      digest=_fingerprint((await getRecord(type,pk))!);
    });
    await _save(prefs,_key(type,pk),{
      'remoteId':record.remoteId,'version':record.version,'seq':record.serverSeq,
      'deleted':record.isDeleted,if(digest!=null) 'digest':digest,
    });
  }

  @override
  Future<void> wipePersonalDataForAccountSwitch() async {
    await db.transaction(() async {
      await db.delete(db.transactions).go();
      await db.delete(db.categoryBudgetLimits).go();
      await db.delete(db.associatedTitles).go();
      await db.delete(db.scannerTemplates).go();
      await db.delete(db.objectives).go();
      await db.delete(db.budgets).go();
      await db.delete(db.categories).go();
      await db.delete(db.wallets).go();
      await db.delete(db.deleteLogs).go();
    });
    _pullWatermark=null;
    _uploading.clear();
    // Clear the binding last so an interrupted wipe cannot expose the old outbox.
    for(final key in prefs.getKeys().where((k)=>k.startsWith(_prefix) && k!='${_prefix}boundUserId')) {
      await _save(prefs,key,null);
    }
    await setBoundUserId(null);
  }
}

class SystemClock implements Clock {
  const SystemClock();
  @override
  DateTime nowUtc()=>DateTime.now().toUtc();
}

class RuntimePersonalSyncCoordinator {
  RuntimePersonalSyncCoordinator({required this.authClient,required this.dataSource,
    required this.ledgerBridge,required this.outboxStore,this.clock=const SystemClock()});
  final AuthClient authClient;
  final PersonalSyncDataSource dataSource;
  final DriftLocalLedgerBridge ledgerBridge;
  final OutboxStore outboxStore;
  final Clock clock;
  bool _busy=false;

  Future<bool> syncPersonalLedgerNow({ConfirmAccountSwitch? confirmAccountSwitch}) async {
    final userId=authClient.currentUserId;
    if(_busy || !authClient.isSignedIn || userId==null) return false;
    _busy=true;
    try {
      final owner=await ledgerBridge.getBoundUserId();
      if(owner==null) await ledgerBridge.setBoundUserId(userId);
      if(owner==null || owner==userId) {
        await ledgerBridge.seedOutboxFromLocalChanges(outboxStore,clock);
      }
      if(authClient.currentUserId!=userId) return false;
      final engine=PersonalSyncEngine(authClient:authClient,dataSource:dataSource,
        ledgerBridge:ledgerBridge,outboxStore:outboxStore,clock:clock,
        confirmAccountSwitch:({required previousUserId,required nextUserId}) async {
          if(confirmAccountSwitch==null) return false;
          final confirmed=await confirmAccountSwitch(previousUserId:previousUserId,nextUserId:nextUserId);
          return confirmed && authClient.currentUserId==nextUserId;
        });
      final outcome=await engine.syncNow();
      return outcome.status==SyncStatus.succeeded && outcome.failedPushCount==0;
    } catch (_) {
      // Keep the durable outbox and cursor for retry without logging ledger data.
      return false;
    } finally {
      ledgerBridge._uploading.clear();
      ledgerBridge._pullWatermark=null;
      _busy=false;
    }
  }
}
