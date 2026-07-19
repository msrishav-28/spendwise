import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/models/settlement.dart';
import 'package:budget/social/repository/splitEngine.dart' show SplitMode;
import 'package:flutter_test/flutter_test.dart';

/// `fromJson` round-trip + tolerance tests for the social models.
///
/// The release-critical property: parsing a Supabase row never throws, even on a
/// malformed/partial row (a bad row must degrade to a safe default, not blank the
/// whole screen). Postgres typing makes malformed rows unlikely, but the client
/// stays defensive (see budget/lib/social/models/parse.dart).
void main() {
  group('SharedExpense.fromJson', () {
    test('parses a well-formed row', () {
      final e = SharedExpense.fromJson({
        'id': 'exp-1',
        'group_id': 'grp-1',
        'description': 'Dinner',
        'total_amount': '30.00',
        'currency': 'USD',
        'paid_by': 'user-a',
        'split_type': 'equal',
        'expense_date': '2026-07-19T00:00:00Z',
        'created_by': 'user-a',
      });
      expect(e.id, 'exp-1');
      expect(e.totalAmount, 30.0);
      expect(e.totalAmountMinor, 3000);
      expect(e.splitType, SplitMode.equal);
      expect(e.isDeleted, isFalse);
    });

    test('tolerates a malformed / partial row without throwing', () {
      final e = SharedExpense.fromJson({
        'id': 'exp-2',
        'description': 'Bad row',
        'total_amount': 'not-money',
        'currency': 'USD',
        'paid_by': 'user-a',
        'split_type': 'unknown-mode',
        'expense_date': 'not-a-date',
        'created_by': 'user-a',
        // no group_id, created_at, deleted_at
      });
      expect(e.totalAmount, 0); // tolerant money fallback
      expect(e.splitType, SplitMode.equal); // enum fallback
      expect(e.groupId, isNull);
      expect(e.expenseDate.millisecondsSinceEpoch, 0); // asDate epoch fallback
    });
  });

  group('ExpenseSplit.fromJson', () {
    test('parses optional raw split inputs', () {
      final s = ExpenseSplit.fromJson({
        'expense_id': 'exp-1',
        'user_id': 'user-b',
        'owed_amount': 15,
        'percent': '50',
        'share_units': 2,
      });
      expect(s.owedAmount, 15.0);
      expect(s.percent, 50);
      expect(s.shareUnits, 2);
      expect(s.exactAmount, isNull);
    });
  });

  group('Settlement.fromJson', () {
    test('parses and 1:1 (null group) is allowed', () {
      final st = Settlement.fromJson({
        'id': 'set-1',
        'from_user': 'a',
        'to_user': 'b',
        'amount': '12.50',
        'currency': 'USD',
        'settled_at': '2026-07-19T00:00:00Z',
        'created_by': 'a',
      });
      expect(st.groupId, isNull);
      expect(st.amount, 12.5);
      expect(st.fromUser, 'a');
    });
  });

  group('SpendGroup / GroupMember.fromJson', () {
    test('defaults currency and enum on absent/unknown', () {
      final g = SpendGroup.fromJson({
        'id': 'g1',
        'name': 'Trip',
        'group_type': 'not-a-type',
        'default_currency': '',
        'created_by': 'a',
      });
      expect(g.groupType, GroupType.other);
      expect(g.defaultCurrency, 'USD');

      final m = GroupMember.fromJson({
        'group_id': 'g1',
        'user_id': 'a',
        'role': 'weird',
      });
      expect(m.role, MemberRole.member);
      expect(m.isActive, isTrue);
    });
  });

  group('Profile.fromJson', () {
    test('defaults currency when blank', () {
      final p = Profile.fromJson({
        'id': 'a',
        'handle': 'alice',
        'display_name': 'Alice',
        'default_currency': '',
      });
      expect(p.defaultCurrency, 'USD');
      expect(p.avatarUrl, isNull);
    });
  });

  group('Friendship.fromJson', () {
    test('status fallback + otherUser', () {
      final f = Friendship.fromJson({
        'id': 'f1',
        'user_a': 'a',
        'user_b': 'b',
        'status': 'garbage',
        'requested_by': 'a',
      });
      expect(f.status, FriendStatus.pending);
      expect(f.otherUser('a'), 'b');
      expect(f.otherUser('b'), 'a');
    });
  });
}
