import 'dart:async';
import 'dart:typed_data';

import 'package:budget/colors.dart';
import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/models/settlement.dart';
import 'package:budget/social/pages/friendsPage.dart';
import 'package:budget/social/pages/groupDetailsPage.dart';
import 'package:budget/social/repository/social_data_source.dart';
import 'package:budget/social/repository/splitEngine.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/defaultPreferences.dart';
import 'package:budget/struct/settings.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeSocialDataSource implements SocialDataSource {
  _FakeSocialDataSource({
    this.friendships = const <Friendship>[],
    this.profiles = const <Profile>[],
    this.members = const <GroupMember>[],
    this.expenses = const <SharedExpense>[],
    this.balances = const <GroupBalanceEntry>[],
  });

  final String me = 'user-me';
  List<Friendship> friendships;
  List<Profile> profiles;
  List<GroupMember> members;
  List<SharedExpense> expenses;
  List<GroupBalanceEntry> balances;

  int getSplitsCalls = 0;
  int getGroupBalancesCalls = 0;
  int removeFriendshipCalls = 0;
  int respondCalls = 0;
  int addMemberCalls = 0;
  int removeOrLeaveCalls = 0;
  bool watchCanceled = false;
  final StreamController<List<SharedExpense>> _expensesController =
      StreamController<List<SharedExpense>>.broadcast();

  @override
  Future<Profile?> findProfileByHandle(String handle) async {
    final String h = handle.trim().toLowerCase();
    for (final Profile p in profiles) {
      if (p.handle.toLowerCase() == h) return p;
    }
    return null;
  }

  @override
  Future<List<Profile>> getProfiles(List<String> ids) async =>
      profiles.where((Profile p) => ids.contains(p.id)).toList();

  @override
  Future<List<Friendship>> listFriendships() async => friendships;

  @override
  Future<Friendship> sendFriendRequest(String otherUserId) async {
    if (otherUserId == me) {
      throw ArgumentError('Cannot add yourself as a friend.');
    }
    final Friendship f = Friendship(
      id: 'fr-new',
      userA: me,
      userB: otherUserId,
      status: FriendStatus.pending,
      requestedBy: me,
    );
    friendships = <Friendship>[...friendships, f];
    return f;
  }

  @override
  Future<void> respondToFriendRequest(
      String friendshipId, FriendStatus status) async {
    respondCalls++;
  }

  @override
  Future<void> removeFriendship(String friendshipId) async {
    removeFriendshipCalls++;
    friendships =
        friendships.where((Friendship f) => f.id != friendshipId).toList();
  }

  @override
  Future<List<SpendGroup>> listGroups() async => const <SpendGroup>[];

  @override
  Future<SpendGroup> createGroup({
    required String name,
    GroupType type = GroupType.other,
    String? emojiIcon,
    String currency = 'USD',
  }) async {
    return SpendGroup(id: 'grp-new', name: name, createdBy: me);
  }

  @override
  Future<void> updateGroup({
    required String id,
    String? name,
    String? emojiIcon,
    GroupType? type,
  }) async {}

  @override
  Future<List<GroupMember>> listMembers(String groupId) async => members;

  @override
  Future<void> addMember(
    String groupId,
    String userId, {
    MemberRole role = MemberRole.member,
  }) async {
    addMemberCalls++;
    members = <GroupMember>[
      ...members,
      GroupMember(groupId: groupId, userId: userId, role: role),
    ];
  }

  @override
  Future<String> createGroupInvite(
    String groupId, {
    Duration expiresIn = const Duration(days: 7),
    int maxUses = 5,
  }) async {
    return 'tok_${'a' * 32}';
  }

  @override
  Future<String> acceptGroupInvite(String token) async => 'grp-1';

  @override
  Future<void> removeOrLeaveGroup(String groupId, String userId) async {
    removeOrLeaveCalls++;
    members = members.where((GroupMember m) => m.userId != userId).toList();
  }

  @override
  Future<List<SharedExpense>> listGroupExpenses(String groupId) async =>
      expenses;

  @override
  Future<List<ExpenseSplit>> getSplits(String expenseId) async {
    getSplitsCalls++;
    return const <ExpenseSplit>[];
  }

  @override
  Future<List<ExpensePayer>> getPayers(String expenseId) async =>
      const <ExpensePayer>[];

  @override
  Future<List<GroupBalanceEntry>> getGroupBalances(String groupId) async {
    getGroupBalancesCalls++;
    return balances;
  }

  @override
  Future<SharedExpense> createExpense({
    required SharedExpense expense,
    required List<ExpenseSplit> splits,
    List<ExpensePayer> payers = const <ExpensePayer>[],
  }) async {
    return expense;
  }

  @override
  Future<int> updateExpense({required String id, int version = 1, String? description}) async => version+1;

  @override
  Future<List<ExpenseComment>> listComments(String expenseId) async => [];

  @override
  Future<ExpenseComment> addComment(String expenseId, String body) async =>
    ExpenseComment(id: 'comment', expenseId: expenseId, author: me, body: body);

  @override
  Future<(String, int)> uploadReceipt({
    required String expenseId, required String groupId, required Uint8List bytes,
    required String contentType, required String ext, int version = 1, String? previousPath,
  }) async => ('receipt', version+1);

  @override
  Future<int> removeReceipt({required String expenseId, required String path, int version = 1}) async => version+1;

  @override
  Future<String> signedReceiptUrl(String path) async => 'https://example.invalid/$path';

  @override
  Future<void> deleteExpense(String expenseId, {int version = 1}) async {
    expenses = expenses.where((SharedExpense e) => e.id != expenseId).toList();
  }

  @override
  Future<List<Settlement>> listSettlements(String groupId) async =>
      const <Settlement>[];

  @override
  Future<Settlement> settleUp({
    String? groupId,
    required String fromUser,
    required String toUser,
    required double amount,
    required String currency,
    String? note,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<List<ActivityEvent>> listGroupActivity(String groupId,
          {int limit = 50}) async =>
      const <ActivityEvent>[];

  @override
  Stream<List<SharedExpense>> watchGroupExpenses(String groupId) {
    _expensesController.onCancel = () {
      watchCanceled = true;
    };
    return _expensesController.stream;
  }

  Future<void> close() => _expensesController.close();
}

Future<void> _initSocialTestSettings() async {
  SharedPreferences.setMockInitialValues(<String, Object>{});
  sharedPreferences = await SharedPreferences.getInstance();
  appStateSettings = await getDefaultPreferences();
}

void main() {
  group('FriendsPage DI behavior (F-012, F-023)', () {
    testWidgets('declining a friend request deletes friendship instead of blocking',
        (WidgetTester tester) async {
      await _initSocialTestSettings();
      final _FakeSocialDataSource fake = _FakeSocialDataSource(
        friendships: const <Friendship>[
          Friendship(
            id: 'fr-1',
            userA: 'user-bob',
            userB: 'user-me',
            status: FriendStatus.pending,
            requestedBy: 'user-bob',
          ),
        ],
        profiles: const <Profile>[
          Profile(id: 'user-bob', handle: 'bob', displayName: 'Bob'),
        ],
      );
      addTearDown(fake.close);

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: FriendsPage(dataSource: fake, currentUserId: 'user-me'),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Bob'), findsOneWidget);
      await tester.tap(find.byTooltip('Decline'));
      await tester.pumpAndSettle();

      expect(fake.removeFriendshipCalls, 1);
      expect(fake.respondCalls, 0);
      expect(find.text('Bob'), findsNothing);
    });
  });

  group('GroupDetailsPage server balances, multi-currency & Realtime (F-005, F-006, F-007, F-013)', () {
    testWidgets(
        'renders per-currency server balances without N+1 queries and unsubscribes Realtime on dispose',
        (WidgetTester tester) async {
      await _initSocialTestSettings();
      final _FakeSocialDataSource fake = _FakeSocialDataSource(
        members: const <GroupMember>[
          GroupMember(groupId: 'grp-1', userId: 'user-me', role: MemberRole.owner),
          GroupMember(groupId: 'grp-1', userId: 'user-bob', role: MemberRole.member),
        ],
        profiles: const <Profile>[
          Profile(id: 'user-me', handle: 'me', displayName: 'Me'),
          Profile(id: 'user-bob', handle: 'bob', displayName: 'Bob'),
        ],
        expenses: <SharedExpense>[
          SharedExpense(
            id: 'exp-usd',
            groupId: 'grp-1',
            description: 'Hotel',
            totalAmount: 100.0,
            currency: 'USD',
            paidBy: 'user-me',
            splitType: SplitMode.equal,
            expenseDate: DateTime.utc(2026, 7, 1),
            createdBy: 'user-me',
          ),
          SharedExpense(
            id: 'exp-eur',
            groupId: 'grp-1',
            description: 'Train',
            totalAmount: 60.0,
            currency: 'EUR',
            paidBy: 'user-bob',
            splitType: SplitMode.equal,
            expenseDate: DateTime.utc(2026, 7, 2),
            createdBy: 'user-bob',
          ),
        ],
        balances: const <GroupBalanceEntry>[
          GroupBalanceEntry(
              userId: 'user-me', currency: 'USD', balanceMinor: 5000),
          GroupBalanceEntry(
              userId: 'user-bob', currency: 'USD', balanceMinor: -5000),
          GroupBalanceEntry(
              userId: 'user-bob', currency: 'EUR', balanceMinor: 3000),
          GroupBalanceEntry(
              userId: 'user-me', currency: 'EUR', balanceMinor: -3000),
        ],
      );
      addTearDown(fake.close);

      await tester.pumpWidget(
        MaterialApp(
          theme: getLightTheme(),
          home: GroupDetailsPage(
            group: const SpendGroup(
              id: 'grp-1',
              name: 'EuroTrip',
              createdBy: 'user-me',
            ),
            dataSource: fake,
            currentUserId: 'user-me',
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Zero N+1 per-expense queries; single server get_group_balances call!
      expect(fake.getGroupBalancesCalls, 1);
      expect(fake.getSplitsCalls, 0);

      // Balances kept separate per currency (never summed 50 USD - 30 EUR = 20 USD!).
      expect(find.textContaining('50.00 USD'), findsWidgets);
      expect(find.textContaining('30.00 EUR'), findsWidgets);

      // Dispose unmounts GroupDetailsPage -> Realtime subscription canceled cleanly.
      await tester.pumpWidget(const MaterialApp(home: SizedBox.shrink()));
      await tester.pumpAndSettle();
      expect(fake.watchCanceled, isTrue);
    });
  });
}
