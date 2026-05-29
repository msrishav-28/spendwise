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

  factory Friendship.fromJson(Map<String, dynamic> json) => Friendship(
        id: asString(json['id']),
        userA: asString(json['user_a']),
        userB: asString(json['user_b']),
        status:
            asEnum(json['status'], FriendStatus.values, FriendStatus.pending),
        requestedBy: asString(json['requested_by']),
      );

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
