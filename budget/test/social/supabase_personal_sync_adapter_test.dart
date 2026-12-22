import 'dart:convert';
import 'dart:typed_data';

import 'package:budget/database/tables.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/repository/socialRepository.dart';
import 'package:budget/social/sync/supabase_personal_sync.dart';
import 'package:budget/social/sync/sync_interfaces.dart';
import 'package:drift/native.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show SupabaseClient;

import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/friendship.dart';
import 'package:flutter_test/flutter_test.dart';

class _Auth implements AuthClient {
  @override
  String currentUserId = 'a';
  @override
  bool get isSignedIn => true;
}

class _Clock implements Clock {
  @override
  DateTime nowUtc() => DateTime.utc(2026, 1, 2);
}

SupabaseClient _client(Future<http.Response> Function(http.Request) respond) {
  final client = SupabaseClient('https://example.invalid', 'test',
      httpClient: MockClient((request) async {
        final response = await respond(request);
        return http.Response.bytes(response.bodyBytes, response.statusCode,
            request: request, headers: response.headers);
      }));
  addTearDown(client.dispose);
  return client;
}

http.Response _json(Object value, [int status = 200]) =>
    http.Response(jsonEncode(value), status, headers: {'content-type': 'application/json'});

void main() {
  final now = _Clock().nowUtc();
  final wallet = TransactionWallet(walletPk: 'w', name: 'Cash', currency: 'kwd', order: 0,
        dateCreated: now, dateTimeModified: now, decimals: 3);
  late SharedPreferences prefs;
  late SharedPrefsOutboxStore outbox;
  late FinanceDatabase database;
  late DriftLocalLedgerBridge bridge;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    database = FinanceDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    bridge = DriftLocalLedgerBridge(database, prefs);
    outbox = SharedPrefsOutboxStore(prefs);
  });

  test('outbox survives recreation, retries and supersession without losing a newer edit', () async {
    await database.into(database.wallets).insert(wallet);
    await bridge.seedOutboxFromLocalChanges(outbox, _Clock());
    final first = (await outbox.pendingMutations()).single;
    await outbox.markFailedAttempt(first.mutationId);
    final restored = (await SharedPrefsOutboxStore(prefs).pendingMutations()).single;
    expect(restored.retryCount, 1);
    expect(restored.idempotencyKey, first.idempotencyKey);
    expect(restored.payload['name'], 'Cash');
    await bridge.seedOutboxFromLocalChanges(outbox, _Clock());
    expect((await outbox.pendingMutations()).single.retryCount, 1);
    await database.update(database.wallets).replace(wallet.copyWith(name: 'Coins'));
    await bridge.seedOutboxFromLocalChanges(outbox, _Clock());
    await outbox.markAcked(first.mutationId);
    expect((await outbox.pendingMutations()).single.payload['name'], 'Coins');
    await outbox.clearAll();
    expect(await outbox.pendingMutations(), isEmpty);
  });

  test('remote updates preserve child FKs and local fields, do not echo, and accept tombstones', () async {
    await database.into(database.wallets).insert(wallet.copyWith(order: 4));
    await database.customStatement('CREATE TRIGGER prevent_replacement BEFORE DELETE ON wallets BEGIN SELECT RAISE(ABORT, "replacement"); END');
    await database.customStatement('PRAGMA recursive_triggers = ON');
    SyncRecord record(int version,{bool deleted = false}) => SyncRecord(
      entityType: PersonalEntityType.wallet, localPk: 'w', remoteId: 'remote',
      version: version, serverSeq: version, updatedAt: now, deletedAt: deleted ? now : null,
      payload: {'name': 'Updated','currency':'KWD'});
    await bridge.applyRemoteRecord(record(2));
    final updated = await database.select(database.wallets).getSingle();
    expect(updated.name, 'Updated');
    expect(updated.order, 4);
    expect((await bridge.getRecord(PersonalEntityType.wallet, 'w'))!.remoteId, 'remote');
    await bridge.seedOutboxFromLocalChanges(outbox, _Clock());
    expect(await outbox.pendingMutations(), isEmpty);
    await database.customStatement('DROP TRIGGER prevent_replacement');
    await bridge.applyRemoteRecord(record(3, deleted: true));
    await bridge.applyRemoteRecord(record(2));
    expect(await database.select(database.wallets).get(), isEmpty);
  });

  test('delete logs queue versioned tombstones and confirmed switches clear ledger and metadata', () async {
    await bridge.setBoundUserId('old');
    await bridge.setLastServerSeq(18);
    await bridge.applyRemoteRecord(SyncRecord(entityType: PersonalEntityType.wallet,
      localPk: 'w', remoteId: 'remote', version: 4, serverSeq: 18, updatedAt: now,
      payload: {'name':'Cash', 'currency':'KWD'}));
    await database.delete(database.wallets).go();
    await database.into(database.deleteLogs).insert(DeleteLog(deleteLogPk: 'd',
      entryPk: 'w', type: DeleteLogType.TransactionWallet, dateTimeModified: now));
    await bridge.seedOutboxFromLocalChanges(outbox, _Clock());
    final pending = (await outbox.pendingMutations()).single;
    expect(pending.isDelete, isTrue);
    expect(pending.baseVersion, 4);
    await database.into(database.wallets).insert(wallet.copyWith(walletPk: 'another'));
    final coordinator = RuntimePersonalSyncCoordinator(authClient: _Auth(), ledgerBridge: bridge,
      outboxStore: outbox, clock: _Clock(), dataSource: SupabasePersonalSyncDataSource(_client((_) async => _json([]))));
    expect(await coordinator.syncPersonalLedgerNow(), isFalse);
    expect(await bridge.getBoundUserId(), 'old');
    expect(await bridge.getLastServerSeq(), 18);
    expect(await outbox.pendingMutations(), hasLength(1));
    expect(await coordinator.syncPersonalLedgerNow(confirmAccountSwitch: ({required previousUserId, required nextUserId}) async =>
      previousUserId == 'old' && nextUserId == 'a'), isTrue);
    expect(await bridge.getBoundUserId(), 'a');
    expect(await bridge.getLastServerSeq(), 0);
    expect(await database.select(database.deleteLogs).get(), isEmpty);
    expect(await database.select(database.wallets).get(), isEmpty);
    expect(await outbox.pendingMutations(), isEmpty);
  });

  Map<String,dynamic> remote(int seq) => {
    'id':'remote-$seq','user_id':'a','local_pk':'pk-$seq','version':2,
    'server_seq':seq,'updated_at':now.toIso8601String(),'name':'Cash','currency':'KWD',
  };

  test('pull merges all seven per-user feeds and advances only to the page boundary', () async {
    final tables=<String>{};
    final source=SupabasePersonalSyncDataSource(_client((request) async {
      final table=request.url.pathSegments.last;
      tables.add(table);
      expect(request.url.queryParameters,containsPair('user_id','eq.a'));
      expect(request.url.queryParameters,containsPair('server_seq','gt.10'));
      expect(request.url.queryParameters['order'],startsWith('server_seq.asc'));
      expect(request.url.queryParameters['limit'],'2');
      return _json(switch(table){
        'personal_wallets'=>[remote(11),remote(14)],
        'personal_categories'=>[remote(12)],
        _=>[],
      });
    }));
    final batch=await source.pullChanges(userId:'a',sinceServerSeq:10,limit:2);
    expect(tables,hasLength(7));
    expect(batch.records.map((r)=>r.serverSeq),[11,12]);
    expect(batch.maxServerSeq,12);
    expect(batch.hasMore,isTrue);
  });

  OutboxMutation mutation({int version=0, double amount=12.345, String currency='kwd'}) =>
      OutboxMutation(mutationId:'m',entityType:PersonalEntityType.transaction,
        localPk:'pk-1',idempotencyKey:'idempotency',baseVersion:version,isDelete:false,
        queuedAt:now,payload:{'wallet_fk':'w','category_fk':'c','amount':amount,
          'currency':currency,'title':'Lunch','occurred_at':now.toIso8601String()});

  test('push resolves parents, converts exact minor units and rejects unsafe amounts before I/O', () async {
    var calls=0;
    final source=SupabasePersonalSyncDataSource(_client((request) async {
      calls++;
      final table=request.url.pathSegments.last;
      if(table!='personal_transactions') {
        final pk=table=='personal_wallets'?'w':'c';
        expect(request.url.queryParameters['user_id'],'eq.a');
        if(request.url.queryParameters.containsKey('id')) return _json({'local_pk':pk,'id':'remote-$pk'});
        expect(request.url.queryParameters['local_pk'],'eq.$pk');
        return _json([{'id':'remote-$pk'}]);
      }
      final body=jsonDecode(request.body) as Map<String,dynamic>;
      expect(body['wallet_id'],'remote-w');
      expect(body['category_id'],'remote-c');
      expect(body['title'],'Lunch');
      expect(body['amount_minor'],12345);
      expect(body['currency'],'KWD');
      expect(body, isNot(contains('amount')));
      expect(body, isNot(contains('name')));
      expect(body, isNot(contains('note')));
      return _json({...remote(1),...body});
    }));
    for(final invalid in [mutation(amount:double.nan),mutation(amount:double.infinity),
      mutation(currency:'bad!'),mutation(amount:1.2345)]) {
      expect((await source.pushMutation(userId:'a',mutation:invalid)).status,SyncPushStatus.rejected);
    }
    expect(calls,0);
    final result=await source.pushMutation(userId:'a',mutation:mutation());
    expect(result.status, SyncPushStatus.applied);
    expect(result.authoritativeRecord!.payload['amount'],12.345);
    expect(result.authoritativeRecord!.payload['wallet_fk'],'w');
  });

  test('duplicate insert and stale update both fetch the authoritative scoped row', () async {
    final source=SupabasePersonalSyncDataSource(_client((request) async {
      if(request.method=='POST') return _json({'code':'23505','message':'duplicate'},409);
      expect(request.url.queryParameters['local_pk'],'eq.pk-1');
      expect(request.url.queryParameters['user_id'],'eq.a');
      if(request.method=='PATCH') {
        expect(request.url.queryParameters['version'],'eq.1');
        return _json({'code':'PGRST116','message':'No rows','details':'The result contains 0 rows'},406);
      }
      return _json([remote(1)]);
    }));
    for(final version in [0,1]) {
      final result=await source.pushMutation(userId:'a',mutation:OutboxMutation(
        entityType:PersonalEntityType.wallet,localPk:'pk-1',mutationId:'m',idempotencyKey:'key',
        baseVersion:version,isDelete:false,payload:{'currency':'KWD','name':'Cash'},queuedAt:now));
      expect(result.status,SyncPushStatus.conflict);
      expect(result.authoritativeRecord!.version,2);
    }
  });

  test('all seven record types round-trip through Drift and seed versioned local changes', () async {
    final rows=<PersonalEntityType,Map<String,dynamic>>{
      PersonalEntityType.wallet:{'currency':'USD','name':'Bank'},
      PersonalEntityType.category:{'name':'Food'},
      PersonalEntityType.budget:{'name':'Monthly','amount':50.0,'starts_on':'2026-01-01','ends_on':'2026-01-31'},
      PersonalEntityType.categoryBudgetLimit:{'amount':20.0,'category_fk':'category','budget_fk':'budget'},
      PersonalEntityType.associatedTitle:{'category_fk':'category','title':'Lunch'},
      PersonalEntityType.objective:{'name':'Save','amount':200.0},
      PersonalEntityType.transaction:{'title':'Lunch','amount':-12.75,'currency':'USD','wallet_fk':'wallet',
        'category_fk':'category','occurred_at':now.toIso8601String()},
    };
    for(final entry in rows.entries) {
      await bridge.applyRemoteRecord(SyncRecord(entityType:entry.key,localPk:entry.key.name,
        remoteId:'uuid-${entry.key.name}',version:3,serverSeq:12,updatedAt:now,payload:entry.value));
    }
    expect(await bridge.readAllRecords(),hasLength(7));
    await bridge.seedOutboxFromLocalChanges(outbox,_Clock());
    expect(await outbox.pendingMutations(),isEmpty);
    await database.customStatement("UPDATE transactions SET amount=-8.25 WHERE transaction_pk='transaction'");
    await bridge.seedOutboxFromLocalChanges(outbox,_Clock());
    final edit=(await outbox.pendingMutations()).single;
    expect(edit.baseVersion,3);
    expect(edit.payload['currency'],'usd');
    expect(edit.payload['amount'],-8.25);
    expect(edit.payload['title'],'Lunch');
    await bridge.wipePersonalDataForAccountSwitch();
    expect(await bridge.readAllRecords(),isEmpty);
    expect(await outbox.pendingMutations(),isEmpty);
  });

  test('a rejected receipt removal never deletes the stored file', () async {
    final methods=<String>[];
    final repo=ExpenseRepository(auth:_Auth(),client:_client((request) async {
      methods.add(request.method);
      return _json({'message':'Conflict','code':'40001'},409);
    }));
    await expectLater(repo.removeReceipt(expenseId:'e',path:'old',version:2),throwsException);
    expect(methods,['POST']);
  });

  test('a local edit during upload survives acknowledgement and uses the new base version', () async {
    await database.into(database.wallets).insert(wallet);
    final client=_client((request) async {
      if(request.method=='GET') return _json([]);
      await database.update(database.wallets).replace(wallet.copyWith(name:'Edited while uploading'));
      return _json({...remote(9),...jsonDecode(request.body) as Map<String,dynamic>});
    });
    final coordinator=RuntimePersonalSyncCoordinator(authClient:_Auth(),ledgerBridge:bridge,
      outboxStore:outbox,clock:_Clock(),dataSource:SupabasePersonalSyncDataSource(client,ledger:bridge));
    expect(await coordinator.syncPersonalLedgerNow(),isTrue);
    expect((await database.select(database.wallets).getSingle()).name,'Edited while uploading');
    expect(await bridge.getLastServerSeq(),0,reason:'Acknowledgement cannot skip intervening edits');
    await bridge.seedOutboxFromLocalChanges(outbox,_Clock());
    final pending=(await outbox.pendingMutations()).single;
    expect(pending.payload['name'],'Edited while uploading');
    expect(pending.baseVersion,2);
  });

  test('friend RPCs validate the pair and rename uses trimmed text', () async {
    final calls = <String, dynamic>{};
    final repo = SocialRepository(auth: _Auth(), client: _client((request) async {
      calls[request.url.pathSegments.last] = jsonDecode(request.body);
      return _json(true);
    }));
    await repo.respondToFriendRequest('a_b', FriendStatus.accepted);
    await repo.removeFriendship('b_a');
    await expectLater(repo.removeFriendship('b_c'), throwsArgumentError);
    await repo.updateGroup(id:'g',name:'  Travel  ');
    expect(calls['respond_to_friend_request'], {'p_other_user_id':'b', 'p_status':'accepted'});
    expect(calls['remove_friendship'], {'p_other_user_id':'b'});
    expect(calls['rename_group']['p_name'],'Travel');
    expect(calls['rename_group']['p_idempotency_key'], isNotEmpty);
  });

  test('comments use user_id and receipt changes follow the versioned RPC in order', () async {
    final calls = <String>[];
    final edits = <Map<String,dynamic>>[];
    final repo = ExpenseRepository(auth: _Auth(), client: _client((request) async {
      final path = request.url.pathSegments.last;
      if (request.url.path.startsWith('/storage/')) {
        calls.add(request.method);
        return _json(request.method=='DELETE' ? [] : {'Key':'receipt'});
      }
      calls.add(path);
      final body = jsonDecode(request.body) as Map<String,dynamic>;
      if (path=='expense_comments') {
        expect(body, {'user_id':'a','expense_id':'e','body':'Hello'});
        return _json({'id':'comment', ...body});
      }
      edits.add(body);
      return _json((body['p_version'] as int)+1);
    }));
    expect((await repo.addComment('e','Hello')).author,'a');
    final v = await repo.updateExpense(id:'e', description:'Lunch',version:4);
    final (path,next) = await repo.uploadReceipt(expenseId:'e',groupId:'g',bytes:Uint8List(2),
      contentType:'image/jpeg',ext:'jpg',version:v,previousPath:'g/e/old.jpg');
    expect(await repo.removeReceipt(expenseId:'e', path:path, version:next),7);
    expect(calls,['expense_comments','update_expense_details','POST','update_expense_details','DELETE','update_expense_details','DELETE']);
    expect(edits.map((e)=>e['p_version']),[4,5,6]);
    expect(edits.map((e)=>e['p_idempotency_key']).toSet(),hasLength(3));
    expect(edits[0]['p_description'],'Lunch');
    expect(edits[1]['p_receipt_path'],path);
    expect(edits[2]['p_clear_receipt'],true);
  });

  test('friendship without a row id uses both participants', () {
    expect(Friendship.fromJson({'user_a': 'a', 'user_b': 'b', 'id': ' '}).id,
        'a_b');
  });

  test('RPC actions have readable summaries and expense verbs', () {
    for (final action in [
      'create_group', 'rename_group', 'add_group_member', 'create_group_invite',
      'accept_group_invite', 'remove_or_leave_group', 'create_shared_expense',
      'update_shared_expense', 'delete_shared_expense', 'create_settlement',
    ]) {
      final event = ActivityEvent.fromJson({'action': action});
      expect(event.summary, isNotEmpty, reason: action);
      expect(event.summary, isNot(contains('_')));
    }
    expect(ActivityVerbWire.fromWire('create_shared_expense'), ActivityVerb.addedExpense);
    expect(ActivityVerbWire.fromWire('update_shared_expense'), ActivityVerb.editedExpense);
    expect(ActivityVerbWire.fromWire('delete_shared_expense'), ActivityVerb.deletedExpense);
    expect(ActivityVerbWire.fromWire('create_settlement'), ActivityVerb.settled);
    expect(ActivityVerbWire.fromWire('accept_group_invite'), ActivityVerb.joined);
  });
}
