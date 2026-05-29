import 'package:budget/social/models/parse.dart';

enum GroupType { trip, home, couple, other }

enum MemberRole { owner, member }

/// A shared-expense group. Named `SpendGroup` to avoid colliding with the
/// generic term `Group`. Mirrors `public.groups` (0003_social.sql).
class SpendGroup {
  final String id;
  final String name;
  final GroupType groupType;
  final String? emojiIcon;
  final String defaultCurrency;
  final String createdBy;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  const SpendGroup({
    required this.id,
    required this.name,
    this.groupType = GroupType.other,
    this.emojiIcon,
    this.defaultCurrency = 'USD',
    required this.createdBy,
    this.createdAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  factory SpendGroup.fromJson(Map<String, dynamic> json) => SpendGroup(
        id: asString(json['id']),
        name: asString(json['name']),
        groupType:
            asEnum(json['group_type'], GroupType.values, GroupType.other),
        emojiIcon: asStringOrNull(json['emoji_icon']),
        defaultCurrency: asString(json['default_currency']).isEmpty
            ? 'USD'
            : asString(json['default_currency']),
        createdBy: asString(json['created_by']),
        createdAt: asDateOrNull(json['created_at']),
        deletedAt: asDateOrNull(json['deleted_at']),
      );

  /// For insert. Server fills id/created_at when omitted; include id when the
  /// client generates the uuid for offline-friendly upserts.
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'group_type': groupType.name,
        if (emojiIcon != null) 'emoji_icon': emojiIcon,
        'default_currency': defaultCurrency,
        'created_by': createdBy,
      };
}

/// A user's membership in a group. Mirrors `public.group_members`.
class GroupMember {
  final String groupId;
  final String userId;
  final MemberRole role;
  final DateTime? joinedAt;
  final DateTime? removedAt;

  const GroupMember({
    required this.groupId,
    required this.userId,
    this.role = MemberRole.member,
    this.joinedAt,
    this.removedAt,
  });

  bool get isActive => removedAt == null;

  factory GroupMember.fromJson(Map<String, dynamic> json) => GroupMember(
        groupId: asString(json['group_id']),
        userId: asString(json['user_id']),
        role: asEnum(json['role'], MemberRole.values, MemberRole.member),
        joinedAt: asDateOrNull(json['joined_at']),
        removedAt: asDateOrNull(json['removed_at']),
      );

  Map<String, dynamic> toJson() => {
        'group_id': groupId,
        'user_id': userId,
        'role': role.name,
      };
}
