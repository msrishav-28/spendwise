import 'dart:typed_data';

import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/settlement.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

/// CRUD for shared expenses, splits, payers, settlements, comments and the
/// activity feed (Phase 5/6). Split *amounts* are computed by the caller using
/// `splitEngine.dart`; this repository only persists them.
///
/// Note on the sum-to-total invariant: the server trigger
/// (`check_splits_sum`, 0003_social.sql) is `deferrable initially deferred`, so
/// it validates at transaction end. We therefore insert all splits for an
/// expense in a SINGLE batched insert (one transaction) — they must sum to the
/// expense total or the insert is rejected. RLS enforces visibility/permissions.
///
/// UNTESTED until run against a live Supabase project.
class ExpenseRepository {
  SupabaseClient get _db => supabase;

  String _requireUid() {
    final id = authService.currentUserId;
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

  /// Create an expense plus its splits (and optional multiple payers).
  /// [splits] must already sum to [expense.totalAmount] (compute via splitEngine);
  /// the server trigger rejects unbalanced splits.
  Future<SharedExpense> createExpense({
    required SharedExpense expense,
    required List<ExpenseSplit> splits,
    List<ExpensePayer> payers = const [],
  }) async {
    final me = _requireUid();
    // Generate the id client-side and insert with return=minimal (no RETURNING).
    // The shared_expenses SELECT policy (can_see_expense) re-queries the table
    // and, as a STABLE function, can't see the in-flight row during an
    // INSERT...RETURNING — which raises 42501. Setting the id ourselves avoids
    // needing the row back and is also offline/idempotency-friendly.
    // (Verified end-to-end against the live project, 2026-05-29.)
    final id = const Uuid().v4();
    final row = {...expense.toJson(), 'id': id, 'created_by': me};
    await _db.from('shared_expenses').insert(row);
    final saved = SharedExpense.fromJson(row);

    // Stamp the real expense id onto children, then batch-insert (single txn so
    // the deferred sum-to-total trigger validates the whole set).
    final splitRows = [
      for (final s in splits) {...s.toJson(), 'expense_id': id},
    ];
    await _db.from('expense_splits').insert(splitRows);

    if (payers.isNotEmpty) {
      final payerRows = [
        for (final p in payers) {...p.toJson(), 'expense_id': id},
      ];
      await _db.from('expense_payers').insert(payerRows);
    }
    return saved;
  }

  /// Partial update on a shared expense (description / expense_date / paid_by).
  /// Amount/split_type changes need delete+recreate because the sum-to-total
  /// trigger validates expense_splits — that's a follow-up.
  Future<void> updateExpense({
    required String id,
    String? description,
    DateTime? expenseDate,
    String? paidBy,
  }) async {
    final patch = <String, dynamic>{};
    if (description != null) patch['description'] = description;
    if (expenseDate != null) {
      patch['expense_date'] = expenseDate.toUtc().toIso8601String();
    }
    if (paidBy != null) patch['paid_by'] = paidBy;
    if (patch.isEmpty) return;
    await _db.from('shared_expenses').update(patch).eq('id', id);
  }

  /// Upload a receipt image to the `receipts` Storage bucket and stamp its
  /// path on shared_expenses.receipt_url. Path: `<groupId>/<expenseId>/<ts>.<ext>`.
  /// RLS (0005) restricts to group members.
  Future<String> uploadReceipt({
    required String expenseId,
    required String groupId,
    required Uint8List bytes,
    required String contentType,
    required String ext,
  }) async {
    final path =
        '$groupId/$expenseId/${DateTime.now().millisecondsSinceEpoch}.$ext';
    await _db.storage.from('receipts').uploadBinary(
          path,
          bytes,
          fileOptions:
              FileOptions(upsert: true, contentType: contentType),
        );
    await _db
        .from('shared_expenses')
        .update({'receipt_url': path}).eq('id', expenseId);
    return path;
  }

  /// Short-lived signed URL to display a private receipt image.
  Future<String> signedReceiptUrl(String path, {int expiresIn = 3600}) {
    return _db.storage.from('receipts').createSignedUrl(path, expiresIn);
  }

  /// Remove a receipt: delete from Storage and clear shared_expenses.receipt_url.
  Future<void> removeReceipt(
      {required String expenseId, required String path}) async {
    await _db.storage.from('receipts').remove([path]);
    await _db
        .from('shared_expenses')
        .update({'receipt_url': null}).eq('id', expenseId);
  }

  /// Soft-delete an expense (cascade removes splits/payers via FK).
  Future<void> deleteExpense(String expenseId) async {
    await _db.from('shared_expenses').update(
        {'deleted_at': DateTime.now().toUtc().toIso8601String()}).eq(
        'id', expenseId);
  }

  // ------------------------------------------------------------- settlements
  Future<List<Settlement>> listSettlements(String groupId) async {
    final rows = await _db
        .from('settlements')
        .select()
        .eq('group_id', groupId)
        .isFilter('deleted_at', null)
        .order('settled_at', ascending: false);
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
    final me = _requireUid();
    final inserted = await _db.from('settlements').insert({
      if (groupId != null) 'group_id': groupId,
      'from_user': fromUser,
      'to_user': toUser,
      'amount': amount,
      'currency': currency,
      if (note != null) 'note': note,
      'created_by': me,
    }).select().single();
    return Settlement.fromJson(inserted);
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
      'author': me,
      'body': body,
    }).select().single();
    return ExpenseComment.fromJson(inserted);
  }

  /// Append an event to a group's activity feed (RLS: actor must = auth.uid()).
  Future<void> recordActivity({
    required String groupId,
    required ActivityVerb verb,
    String? objectId,
    required String summary,
  }) async {
    final me = _requireUid();
    await _db.from('activity').insert({
      'group_id': groupId,
      'actor': me,
      'verb': verb.wire,
      if (objectId != null) 'object_id': objectId,
      'summary': summary,
    });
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

  /// Live stream of a group's expenses (for the group detail screen).
  Stream<List<SharedExpense>> watchGroupExpenses(String groupId) {
    return _db
        .from('shared_expenses')
        .stream(primaryKey: ['id'])
        .eq('group_id', groupId)
        .order('expense_date', ascending: false)
        .map((rows) => rows.map(SharedExpense.fromJson).toList());
  }
}

/// Shared singleton (matches the app's existing global-instance style).
final ExpenseRepository expenseRepository = ExpenseRepository();
