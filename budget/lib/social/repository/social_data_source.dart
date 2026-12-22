import 'dart:typed_data';

import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/models/settlement.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/repository/socialRepository.dart';

/// Server-computed per-user, per-currency balance row returned by
/// `public.get_group_balances(p_group_id)`.
class GroupBalanceEntry {
  const GroupBalanceEntry({
    required this.userId,
    required this.currency,
    required this.balanceMinor,
  });

  final String userId;
  final String currency;
  final int balanceMinor;

  factory GroupBalanceEntry.fromJson(Map<String, dynamic> json) {
    final Object? rawMinor = json['balance_minor'];
    final int minor = rawMinor is num
        ? rawMinor.round()
        : (int.tryParse(rawMinor?.toString() ?? '') ?? 0);
    return GroupBalanceEntry(
      userId: (json['user_id'] ?? '').toString(),
      currency: (json['currency'] ?? 'USD').toString().trim(),
      balanceMinor: minor,
    );
  }
}

/// Pure DI interface decoupling Spendwise social UI from Supabase singletons so
/// every social journey is 100% testable in memory.
abstract interface class SocialDataSource {
  Future<Profile?> findProfileByHandle(String handle);
  Future<List<Profile>> getProfiles(List<String> ids);
  Future<List<Friendship>> listFriendships();
  Future<Friendship> sendFriendRequest(String otherUserId);
  Future<void> respondToFriendRequest(String friendshipId, FriendStatus status);
  Future<void> removeFriendship(String friendshipId);

  Future<List<SpendGroup>> listGroups();
  Future<SpendGroup> createGroup({
    required String name,
    GroupType type = GroupType.other,
    String? emojiIcon,
    String currency = 'USD',
  });
  Future<void> updateGroup({
    required String id,
    String? name,
    String? emojiIcon,
    GroupType? type,
  });
  Future<List<GroupMember>> listMembers(String groupId);
  Future<void> addMember(
    String groupId,
    String userId, {
    MemberRole role = MemberRole.member,
  });
  Future<String> createGroupInvite(
    String groupId, {
    Duration expiresIn = const Duration(days: 7),
    int maxUses = 5,
  });
  Future<String> acceptGroupInvite(String token);
  Future<void> removeOrLeaveGroup(String groupId, String userId);

  Future<List<SharedExpense>> listGroupExpenses(String groupId);
  Future<List<ExpenseSplit>> getSplits(String expenseId);
  Future<List<ExpensePayer>> getPayers(String expenseId);
  Future<List<GroupBalanceEntry>> getGroupBalances(String groupId);

  Future<SharedExpense> createExpense({
    required SharedExpense expense,
    required List<ExpenseSplit> splits,
    List<ExpensePayer> payers = const <ExpensePayer>[],
  });
  Future<void> deleteExpense(String expenseId, {int version = 1});
  Future<int> updateExpense({required String id, int version = 1, String? description});
  Future<List<ExpenseComment>> listComments(String expenseId);
  Future<ExpenseComment> addComment(String expenseId, String body);
  Future<(String, int)> uploadReceipt({
    required String expenseId, required String groupId, required Uint8List bytes,
    required String contentType, required String ext, int version = 1, String? previousPath,
  });
  Future<int> removeReceipt({required String expenseId, required String path, int version = 1});
  Future<String> signedReceiptUrl(String path);

  Future<List<Settlement>> listSettlements(String groupId);
  Future<Settlement> settleUp({
    String? groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    required String currency,
    String? note,
  });

  Future<List<ActivityEvent>> listGroupActivity(String groupId,
      {int limit = 50});
  Stream<List<SharedExpense>> watchGroupExpenses(String groupId);
}

/// Production implementation delegating to [SocialRepository] &
/// [ExpenseRepository].
class SupabaseSocialDataSource implements SocialDataSource {
  SupabaseSocialDataSource({
    SocialRepository? socialRepo,
    ExpenseRepository? expenseRepo,
  })  : _social = socialRepo ?? socialRepository,
        _expense = expenseRepo ?? expenseRepository;

  final SocialRepository _social;
  final ExpenseRepository _expense;

  @override
  Future<Profile?> findProfileByHandle(String handle) =>
      _social.findProfileByHandle(handle);

  @override
  Future<List<Profile>> getProfiles(List<String> ids) =>
      _social.getProfiles(ids);

  @override
  Future<List<Friendship>> listFriendships() => _social.listFriendships();

  @override
  Future<Friendship> sendFriendRequest(String otherUserId) =>
      _social.sendFriendRequest(otherUserId);

  @override
  Future<void> respondToFriendRequest(
          String friendshipId, FriendStatus status) =>
      _social.respondToFriendRequest(friendshipId, status);

  @override
  Future<void> removeFriendship(String friendshipId) =>
      _social.removeFriendship(friendshipId);

  @override
  Future<List<SpendGroup>> listGroups() => _social.listGroups();

  @override
  Future<SpendGroup> createGroup({
    required String name,
    GroupType type = GroupType.other,
    String? emojiIcon,
    String currency = 'USD',
  }) =>
      _social.createGroup(
        name: name,
        type: type,
        emojiIcon: emojiIcon,
        currency: currency,
      );

  @override
  Future<void> updateGroup({
    required String id,
    String? name,
    String? emojiIcon,
    GroupType? type,
  }) =>
      _social.updateGroup(
        id: id,
        name: name,
        emojiIcon: emojiIcon,
        type: type,
      );

  @override
  Future<List<GroupMember>> listMembers(String groupId) =>
      _social.listMembers(groupId);

  @override
  Future<void> addMember(
    String groupId,
    String userId, {
    MemberRole role = MemberRole.member,
  }) =>
      _social.addMember(groupId, userId, role: role);

  @override
  Future<String> createGroupInvite(
    String groupId, {
    Duration expiresIn = const Duration(days: 7),
    int maxUses = 5,
  }) =>
      _social.createGroupInvite(groupId, expiresIn: expiresIn, maxUses: maxUses);

  @override
  Future<String> acceptGroupInvite(String token) =>
      _social.acceptGroupInvite(token);

  @override
  Future<void> removeOrLeaveGroup(String groupId, String userId) =>
      _social.removeOrLeaveGroup(groupId, userId);

  @override
  Future<List<SharedExpense>> listGroupExpenses(String groupId) =>
      _expense.listGroupExpenses(groupId);

  @override
  Future<List<ExpenseSplit>> getSplits(String expenseId) =>
      _expense.getSplits(expenseId);

  @override
  Future<List<ExpensePayer>> getPayers(String expenseId) =>
      _expense.getPayers(expenseId);

  @override
  Future<List<GroupBalanceEntry>> getGroupBalances(String groupId) =>
      _expense.getGroupBalances(groupId);

  @override
  Future<SharedExpense> createExpense({
    required SharedExpense expense,
    required List<ExpenseSplit> splits,
    List<ExpensePayer> payers = const <ExpensePayer>[],
  }) =>
      _expense.createExpense(expense: expense, splits: splits, payers: payers);

  @override
  Future<int> updateExpense({required String id, int version = 1, String? description}) =>
    _expense.updateExpense(id: id, version: version, description: description);

  @override
  Future<List<ExpenseComment>> listComments(String expenseId) => _expense.listComments(expenseId);

  @override
  Future<ExpenseComment> addComment(String expenseId, String body) => _expense.addComment(expenseId, body);

  @override
  Future<(String, int)> uploadReceipt({
    required String expenseId, required String groupId, required Uint8List bytes,
    required String contentType, required String ext, int version = 1, String? previousPath,
  }) => _expense.uploadReceipt(expenseId: expenseId, groupId: groupId, bytes: bytes,
    contentType: contentType, ext: ext, version: version, previousPath: previousPath);

  @override
  Future<int> removeReceipt({required String expenseId, required String path, int version = 1}) =>
    _expense.removeReceipt(expenseId: expenseId, path: path, version: version);

  @override
  Future<String> signedReceiptUrl(String path) => _expense.signedReceiptUrl(path);

  @override
  Future<void> deleteExpense(String expenseId, {int version = 1}) =>
      _expense.deleteExpense(expenseId, version: version);

  @override
  Future<List<Settlement>> listSettlements(String groupId) =>
      _expense.listSettlements(groupId);

  @override
  Future<Settlement> settleUp({
    String? groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    required String currency,
    String? note,
  }) =>
      _expense.settleUp(
        groupId: groupId,
        fromUser: fromUser,
        toUser: toUser,
        amount: amount,
        currency: currency,
        note: note,
      );

  @override
  Future<List<ActivityEvent>> listGroupActivity(String groupId,
          {int limit = 50}) =>
      _expense.listGroupActivity(groupId, limit: limit);

  @override
  Stream<List<SharedExpense>> watchGroupExpenses(String groupId) =>
      _expense.watchGroupExpenses(groupId);
}

final SocialDataSource defaultSocialDataSource = SupabaseSocialDataSource();
