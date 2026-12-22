import 'dart:typed_data';

import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/parse.dart';
import 'package:budget/social/models/settlement.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/social_data_source.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/social/sync/sync_interfaces.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class ExpenseRepository {
  ExpenseRepository({SupabaseClient? client, AuthClient? auth})
      : _client = client, _auth = auth ?? authService;

  final SupabaseClient? _client;
  final AuthClient _auth;
  SupabaseClient get _db => _client ?? supabase;

  String _requireUid() {
    final id = _auth.currentUserId;
    if (id == null) {
      throw StateError('Must be signed in to use shared expenses.');
    }
    return id;
  }

  // ---------------------------------------------------------------- expenses
  Future<List<SharedExpense>> listGroupExpenses(String groupId) async {
    final rows = await _db
        .from('shared_expenses')
        .select()
        .eq('group_id', groupId)
        .isFilter('deleted_at', null)
        .order('expense_date', ascending: false);
    return rows.map(SharedExpense.fromJson).toList();
  }

  Future<List<ExpenseSplit>> getSplits(String expenseId) async {
    final rows =
        await _db.from('expense_splits').select().eq('expense_id', expenseId);
    return rows.map(ExpenseSplit.fromJson).toList();
  }

  Future<List<ExpensePayer>> getPayers(String expenseId) async {
    final rows =
        await _db.from('expense_payers').select().eq('expense_id', expenseId);
    return rows.map(ExpensePayer.fromJson).toList();
  }

  Future<List<GroupBalanceEntry>> getGroupBalances(String groupId) async {
    final dynamic rows = await _db.rpc(
      'get_group_balances',
      params: <String, dynamic>{'p_group_id': groupId},
    );
    if (rows is! List) return const <GroupBalanceEntry>[];
    return rows
        .whereType<Map>()
        .map((Map r) => GroupBalanceEntry.fromJson(Map<String, dynamic>.from(r)))
        .toList();
  }

  /// Create an expense atomically via `public.create_shared_expense` RPC.
  Future<SharedExpense> createExpense({
    required SharedExpense expense,
    required List<ExpenseSplit> splits,
    List<ExpensePayer> payers = const [],
  }) async {
    final String me = _requireUid();
    final int totalMinor = expense.totalAmountMinor;
    final List<Map<String, dynamic>> payerPayload = payers.isNotEmpty
        ? <Map<String, dynamic>>[
            for (final ExpensePayer p in payers)
              <String, dynamic>{
                'user_id': p.userId,
                'amount_minor': moneyToMinor(p.amount),
              },
          ]
        : <Map<String, dynamic>>[
            <String, dynamic>{
              'user_id': expense.paidBy,
              'amount_minor': totalMinor,
            },
          ];
    final List<Map<String, dynamic>> splitPayload = <Map<String, dynamic>>[
      for (final ExpenseSplit s in splits)
        <String, dynamic>{
          'user_id': s.userId,
          'owed_minor': moneyToMinor(s.owedAmount),
          if (s.exactAmount != null) 'exact_minor': moneyToMinor(s.exactAmount!),
          if (s.adjustment != null)
            'adjustment_minor': moneyToMinor(s.adjustment!),
        },
    ];
    final dynamic res = await _db.rpc(
      'create_shared_expense',
      params: <String, dynamic>{
        'p_group_id': expense.groupId,
        'p_description': expense.description,
        'p_total_minor': totalMinor,
        'p_currency': expense.currency,
        'p_split_type': expense.splitType.name,
        'p_payers': payerPayload,
        'p_splits': splitPayload,
        'p_idempotency_key': const Uuid().v4(),
        'p_expense_date': expense.expenseDate.toUtc().toIso8601String().split('T').first,
        if (expense.receiptUrl != null) 'p_receipt_path': expense.receiptUrl,
      },
    );
    final String savedId = res.toString();
    return SharedExpense(
      id: savedId,
      groupId: expense.groupId,
      description: expense.description,
      categoryEmoji: expense.categoryEmoji,
      totalAmount: expense.totalAmount,
      version: 1,
      currency: expense.currency,
      paidBy: expense.paidBy,
      splitType: expense.splitType,
      expenseDate: expense.expenseDate,
      receiptUrl: expense.receiptUrl,
      createdBy: me,
    );
  }

  Future<int> updateExpense({
    required String id,
    int version = 1,
    String? description,
  }) => description == null ? Future.value(version) :
      _updateDetails(id, version, {'p_description': description});

  Future<int> _updateDetails(String id, int version, Map<String, dynamic> patch) async {
    final result = await _db.rpc('update_expense_details', params: {
      'p_expense_id': id,
      'p_version': version,
      'p_idempotency_key': const Uuid().v4(),
      ...patch,
    });
    return result as int;
  }

  Future<(String, int)> uploadReceipt({
    required String expenseId,
    required String groupId,
    required Uint8List bytes,
    required String contentType,
    required String ext,
    int version = 1,
    String? previousPath,
  }) async {
    final path = '$groupId/$expenseId/${const Uuid().v4()}.$ext';
    await _db.storage.from('receipts').uploadBinary(
          path, bytes, fileOptions: FileOptions(contentType: contentType),
        );
    final int next;
    try {
      next = await _updateDetails(expenseId, version, {'p_receipt_path': path});
    } on PostgrestException {
      // Only a definitive RPC rejection makes it safe to discard the upload.
      await _discardReceipt(path);
      rethrow;
    }
    if (previousPath != null && previousPath.isNotEmpty && previousPath != path) {
      await _discardReceipt(previousPath);
    }
    return (path, next);
  }

  Future<void> _discardReceipt(String path) async {
    try {
      await _db.storage.from('receipts').remove([path]);
    } on Exception {
      // The row already committed. Cleanup must not hide its new version.
    }
  }

  /// Short-lived signed URL to display a private receipt image.
  Future<String> signedReceiptUrl(String path, {int expiresIn = 3600}) {
    return _db.storage.from('receipts').createSignedUrl(path, expiresIn);
  }

  Future<int> removeReceipt({
    required String expenseId, required String path, int version = 1,
  }) async {
    final next = await _updateDetails(expenseId, version, {'p_clear_receipt': true});
    await _discardReceipt(path);
    return next;
  }

  /// Soft-delete an expense atomically via `public.delete_shared_expense`.
  Future<void> deleteExpense(String expenseId, {int version = 1}) async {
    await _db.rpc(
      'delete_shared_expense',
      params: <String, dynamic>{
        'p_expense_id': expenseId,
        'p_version': version,
        'p_idempotency_key': const Uuid().v4(),
      },
    );
  }

  // ------------------------------------------------------------- settlements
  Future<List<Settlement>> listSettlements(String groupId) async {
    final rows = await _db
        .from('settlements')
        .select()
        .eq('group_id', groupId)
        .isFilter('deleted_at', null)
        .order('created_at', ascending: false);
    return rows.map(Settlement.fromJson).toList();
  }

  Future<Settlement> settleUp({
    String? groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    required String currency,
    String? note,
  }) async {
    final String me = _requireUid();
    final int amountMinor = moneyToMinor(amount);
    final dynamic res = await _db.rpc(
      'create_settlement',
      params: <String, dynamic>{
        'p_group_id': groupId,
        'p_from_user': fromUser,
        'p_to_user': toUser,
        'p_amount_minor': amountMinor,
        'p_currency': currency,
        'p_idempotency_key': const Uuid().v4(),
      },
    );
    return Settlement(
      id: res.toString(),
      groupId: groupId,
      fromUser: fromUser,
      toUser: toUser,
      amount: minorToMoney(amountMinor),
      currency: currency,
      note: note,
      settledAt: DateTime.now().toUtc(),
      createdBy: me,
    );
  }

  // -------------------------------------------------------- comments & feed
  Future<List<ExpenseComment>> listComments(String expenseId) async {
    final rows = await _db
        .from('expense_comments')
        .select()
        .eq('expense_id', expenseId)
        .order('created_at');
    return rows.map(ExpenseComment.fromJson).toList();
  }

  Future<ExpenseComment> addComment(String expenseId, String body) async {
    final me = _requireUid();
    final inserted = await _db.from('expense_comments').insert({
      'expense_id': expenseId,
      'user_id': me,
      'body': body,
    }).select().single();
    return ExpenseComment.fromJson(inserted);
  }

  @Deprecated('The social RPCs record activity atomically.')
  Future<void> recordActivity({
    required String groupId,
    required ActivityVerb verb,
    String? objectId,
    required String summary,
  }) async {
    // Retained for compatibility with older callers.
  }

  Future<List<ActivityEvent>> listGroupActivity(String groupId,
      {int limit = 50}) async {
    final rows = await _db
        .from('activity')
        .select()
        .eq('group_id', groupId)
        .order('created_at', ascending: false)
        .limit(limit);
    return rows.map(ActivityEvent.fromJson).toList();
  }

  /// Live stream of active (non-deleted) group expenses.
  Stream<List<SharedExpense>> watchGroupExpenses(String groupId) {
    return _db
        .from('shared_expenses')
        .stream(primaryKey: ['id'])
        .eq('group_id', groupId)
        .order('expense_date', ascending: false)
        .map((rows) => rows
            .map(SharedExpense.fromJson)
            .where((SharedExpense e) => !e.isDeleted)
            .toList());
  }
}

/// Shared singleton (matches the app's existing global-instance style).
final ExpenseRepository expenseRepository = ExpenseRepository();
