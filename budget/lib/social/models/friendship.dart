import 'package:budget/social/models/parse.dart';

enum FriendStatus { pending, accepted, blocked }

/// A symmetric friendship, stored once with canonical ordering (userA < userB).
/// Mirrors `public.friendships` (0003_social.sql).
class Friendship {
  final String id;
  final String userA;
  final String userB;
  final FriendStatus status;
  final String requestedBy;

  const Friendship({
    required this.id,
    required this.userA,
    required this.userB,
    required this.status,
    required this.requestedBy,
  });

  factory Friendship.fromJson(Map<String, dynamic> json) {
    final a = asString(json['user_a']);
    final b = asString(json['user_b']);
    final id = asString(json['id']).trim();
    return Friendship(
        id: id.isEmpty ? '${a}_$b' : id,
        userA: a,
        userB: b,
        status:
            asEnum(json['status'], FriendStatus.values, FriendStatus.pending),
        requestedBy: asString(json['requested_by']),
      );

  }

  static String otherUserId(String friendshipId, String me) {
    final parts = friendshipId.trim().split('_');
    if (parts.length == 1 && parts.single.isNotEmpty && parts.single != me) {
      return parts.single;
    }
    if (parts.length == 2 && parts.contains(me) &&
        !parts.contains('') && parts.first != parts.last) {
      return parts.first == me ? parts.last : parts.first;
    }
    throw ArgumentError('Invalid friendship participants.');
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'user_a': userA,
        'user_b': userB,
        'status': status.name,
        'requested_by': requestedBy,
      };

  /// The other participant relative to [me].
  String otherUser(String me) => me == userA ? userB : userA;
}
