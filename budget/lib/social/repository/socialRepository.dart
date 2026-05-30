import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// CRUD + streams for the social graph (friends & groups) over Supabase.
///
/// Phase 4 scope. Row visibility/permissions are enforced server-side by RLS
/// (budget/supabase/migrations/0003_social.sql) — these methods assume the
/// caller is signed in. UNTESTED until run against a live Supabase project;
/// expense/settlement repositories + an offline outbox come in later phases.
class SocialRepository {
  SupabaseClient get _db => supabase;

  String _requireUid() {
    final id = authService.currentUserId;
    if (id == null) {
      throw StateError('Must be signed in to use social features.');
    }
    return id;
  }

  // ------------------------------------------------------------------ friends
  /// Look up a user by handle (via the SECURITY DEFINER RPC, so it works even
  /// before a friendship/group connection exists). Returns null if not found.
  Future<Profile?> findProfileByHandle(String handle) async {
    final res = await _db.rpc(
      'find_profile_by_handle',
      params: {'p_handle': handle.trim().toLowerCase()},
    );
    if (res is List && res.isNotEmpty) {
      return Profile.fromJson(Map<String, dynamic>.from(res.first as Map));
    }
    return null;
  }

  /// Fetch profiles by id (only those RLS lets you see — friends/co-members).
  /// Used to resolve display names across the social screens.
  Future<List<Profile>> getProfiles(List<String> ids) async {
    if (ids.isEmpty) return [];
    final rows = await _db.from('profiles').select().inFilter('id', ids);
    return rows.map(Profile.fromJson).toList();
  }

  Future<List<Friendship>> listFriendships() async {
    final rows = await _db.from('friendships').select();
    return rows.map(Friendship.fromJson).toList();
  }

  Future<Friendship> sendFriendRequest(String otherUserId) async {
    final me = _requireUid();
    final ordered = [me, otherUserId]..sort(); // canonical user_a < user_b
    final inserted = await _db.from('friendships').insert({
      'user_a': ordered[0],
      'user_b': ordered[1],
      'status': FriendStatus.pending.name,
      'requested_by': me,
    }).select().single();
    return Friendship.fromJson(inserted);
  }

  Future<void> respondToFriendRequest(
      String friendshipId, FriendStatus status) async {
    await _db
        .from('friendships')
        .update({'status': status.name}).eq('id', friendshipId);
  }

  Future<void> removeFriendship(String friendshipId) async {
    await _db.from('friendships').delete().eq('id', friendshipId);
  }

  // ------------------------------------------------------------------- groups
  Future<List<SpendGroup>> listGroups() async {
    final rows =
        await _db.from('groups').select().isFilter('deleted_at', null);
    return rows.map(SpendGroup.fromJson).toList();
  }

  Future<SpendGroup> createGroup({
    required String name,
    GroupType type = GroupType.other,
    String? emojiIcon,
    String currency = 'USD',
  }) async {
    final me = _requireUid();
    final inserted = await _db.from('groups').insert({
      'name': name,
      'group_type': type.name,
      if (emojiIcon != null) 'emoji_icon': emojiIcon,
      'default_currency': currency,
      'created_by': me,
    }).select().single();
    final group = SpendGroup.fromJson(inserted);
    // The creator joins as owner.
    await _db.from('group_members').insert({
      'group_id': group.id,
      'user_id': me,
      'role': MemberRole.owner.name,
    });
    return group;
  }

  Future<void> updateGroup({
    required String id,
    String? name,
    String? emojiIcon,
    GroupType? type,
  }) async {
    final patch = <String, dynamic>{};
    if (name != null) patch['name'] = name;
    if (emojiIcon != null) patch['emoji_icon'] = emojiIcon;
    if (type != null) patch['group_type'] = type.name;
    if (patch.isEmpty) return;
    await _db.from('groups').update(patch).eq('id', id);
  }

  Future<List<GroupMember>> listMembers(String groupId) async {
    final rows =
        await _db.from('group_members').select().eq('group_id', groupId);
    return rows.map(GroupMember.fromJson).toList();
  }

  Future<void> addMember(
    String groupId,
    String userId, {
    MemberRole role = MemberRole.member,
  }) async {
    await _db.from('group_members').insert({
      'group_id': groupId,
      'user_id': userId,
      'role': role.name,
    });
  }

  Future<void> leaveGroup(String groupId) async {
    final me = _requireUid();
    await _db
        .from('group_members')
        .update({'removed_at': DateTime.now().toUtc().toIso8601String()})
        .eq('group_id', groupId)
        .eq('user_id', me);
  }

  /// Live stream of the groups the current user belongs to (membership table).
  /// Used to keep the Groups list fresh; unsubscribe by cancelling.
  Stream<List<GroupMember>> watchMyMemberships() {
    final me = _requireUid();
    return _db
        .from('group_members')
        .stream(primaryKey: ['group_id', 'user_id'])
        .eq('user_id', me)
        .map((rows) => rows.map(GroupMember.fromJson).toList());
  }
}

/// Shared singleton (matches the app's existing global-instance style).
final SocialRepository socialRepository = SocialRepository();
