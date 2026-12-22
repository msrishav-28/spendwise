import 'dart:math';

import 'package:budget/social/models/friendship.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/supabaseConfig.dart';
import 'package:budget/social/sync/sync_interfaces.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

class SocialRepository {
  SocialRepository({SupabaseClient? client, AuthClient? auth})
      : _client = client, _auth = auth ?? authService;

  final SupabaseClient? _client;
  final AuthClient _auth;
  SupabaseClient get _db => _client ?? supabase;

  String _requireUid() {
    final id = _auth.currentUserId;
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
    if (otherUserId == me) {
      throw ArgumentError('Cannot add yourself as a friend.');
    }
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
    await _db.rpc('respond_to_friend_request', params: {
      'p_other_user_id': Friendship.otherUserId(friendshipId, _requireUid()),
      'p_status': status.name,
    });
  }

  Future<void> removeFriendship(String friendshipId) async {
    await _db.rpc('remove_friendship', params: {
      'p_other_user_id': Friendship.otherUserId(friendshipId, _requireUid()),
    });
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
    final String me = _requireUid();
    final String trimmedName = name.trim();
    if (trimmedName.isEmpty) {
      throw ArgumentError('Group name is required.');
    }
    final dynamic res = await _db.rpc(
      'create_group',
      params: <String, dynamic>{
        'p_name': trimmedName,
        'p_idempotency_key': const Uuid().v4(),
      },
    );
    final String groupId = res.toString();
    final Map<String, dynamic> row =
        await _db.from('groups').select().eq('id', groupId).single();
    return SpendGroup.fromJson(<String, dynamic>{
      ...row,
      if (emojiIcon != null) 'emoji_icon': emojiIcon,
      'group_type': type.name,
      'default_currency': currency,
      'created_by': me,
    });
  }

  Future<void> updateGroup({
    required String id,
    String? name,
    String? emojiIcon,
    GroupType? type,
  }) async {
    if (name == null) return;
    await _db.rpc('rename_group', params: {
      'p_group_id': id,
      'p_name': name.trim(),
      'p_idempotency_key': const Uuid().v4(),
    });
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
    await _db.rpc(
      'add_group_member',
      params: <String, dynamic>{
        'p_group_id': groupId,
        'p_user_id': userId,
        'p_idempotency_key': const Uuid().v4(),
        'p_role': role.name,
      },
    );
  }

  /// Generates a cryptographically strong invite token (48 chars), registers
  /// its SHA-256 digest via `create_group_invite`, and returns the plaintext token.
  Future<String> createGroupInvite(
    String groupId, {
    Duration expiresIn = const Duration(days: 7),
    int maxUses = 5,
  }) async {
    const String alphabet =
        'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final Random rng = Random.secure();
    final String token = List<String>.generate(
      48,
      (_) => alphabet[rng.nextInt(alphabet.length)],
    ).join();
    await _db.rpc(
      'create_group_invite',
      params: <String, dynamic>{
        'p_group_id': groupId,
        'p_token': token,
        'p_expires_at': DateTime.now().toUtc().add(expiresIn).toIso8601String(),
        'p_max_uses': maxUses,
        'p_idempotency_key': const Uuid().v4(),
      },
    );
    return token;
  }

  Future<String> acceptGroupInvite(String token) async {
    final dynamic gid = await _db.rpc(
      'accept_group_invite',
      params: <String, dynamic>{
        'p_token': token.trim(),
        'p_idempotency_key': const Uuid().v4(),
      },
    );
    return gid.toString();
  }

  Future<void> removeOrLeaveGroup(String groupId, String userId) async {
    await _db.rpc(
      'remove_or_leave_group',
      params: <String, dynamic>{
        'p_group_id': groupId,
        'p_user_id': userId,
        'p_idempotency_key': const Uuid().v4(),
      },
    );
  }

  Future<void> leaveGroup(String groupId) async {
    final String me = _requireUid();
    await removeOrLeaveGroup(groupId, me);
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
