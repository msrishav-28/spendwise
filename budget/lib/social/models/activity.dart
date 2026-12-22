import 'package:budget/social/models/parse.dart';

/// Activity-feed verbs (matches the strings written to `public.activity.verb`).
enum ActivityVerb {
  addedExpense,
  editedExpense,
  deletedExpense,
  settled,
  commented,
  joined,
  unknown,
}

extension ActivityVerbWire on ActivityVerb {
  /// Snake_case wire value stored in the DB.
  String get wire => switch (this) {
        ActivityVerb.addedExpense => 'added_expense',
        ActivityVerb.editedExpense => 'edited_expense',
        ActivityVerb.deletedExpense => 'deleted_expense',
        ActivityVerb.settled => 'settled',
        ActivityVerb.commented => 'commented',
        ActivityVerb.joined => 'joined',
        ActivityVerb.unknown => 'unknown',
      };

  // Group management has no dedicated icon in the legacy feed. Keep its
  // neutral verb and display the precise action in the subtitle.
  static const actions = {
    'create_group': (ActivityVerb.unknown, 'Created the group'),
    'rename_group': (ActivityVerb.unknown, 'Renamed the group'),
    'add_group_member': (ActivityVerb.unknown, 'Added a group member'),
    'create_group_invite': (ActivityVerb.unknown, 'Created a group invite'),
    'accept_group_invite': (ActivityVerb.joined, 'Accepted a group invite'),
    'remove_or_leave_group': (ActivityVerb.unknown, 'A member left or was removed'),
    'create_shared_expense': (ActivityVerb.addedExpense, 'Added an expense'),
    'update_shared_expense': (ActivityVerb.editedExpense, 'Updated an expense'),
    'delete_shared_expense': (ActivityVerb.deletedExpense, 'Deleted an expense'),
    'create_settlement': (ActivityVerb.settled, 'Recorded a settlement'),
  };

  static ActivityVerb fromWire(String? v) => actions[v]?.$1 ?? switch (v) {
        'added_expense' => ActivityVerb.addedExpense,
        'edited_expense' => ActivityVerb.editedExpense,
        'deleted_expense' => ActivityVerb.deletedExpense,
        'settled' => ActivityVerb.settled,
        'commented' => ActivityVerb.commented,
        'joined' => ActivityVerb.joined,
        _ => ActivityVerb.unknown,
      };
}

/// A single activity-feed event. Mirrors `public.activity` (0003_social.sql).
class ActivityEvent {
  final String id;
  final String? groupId;
  final String actor;
  final ActivityVerb verb;
  final String? objectId;
  final String summary;
  final DateTime createdAt;

  const ActivityEvent({
    required this.id,
    this.groupId,
    required this.actor,
    required this.verb,
    this.objectId,
    required this.summary,
    required this.createdAt,
  });

  factory ActivityEvent.fromJson(Map<String, dynamic> json) {
    final action = asString(json['action'] ?? json['verb']);
    final summary = asString(json['summary']).trim();
    return ActivityEvent(
        id: asString(json['id']),
        groupId: asStringOrNull(json['group_id']),
        actor: asString(json['actor_id'] ?? json['actor']),
        verb: ActivityVerbWire.fromWire(action),
        objectId: asStringOrNull(json['entity_id'] ?? json['object_id']),
        summary: summary.isNotEmpty ? summary : ActivityVerbWire.actions[action]?.$2 ?? 'Group activity',
        createdAt: asDate(json['created_at']),
      );

  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (groupId != null) 'group_id': groupId,
        'actor': actor,
        'verb': verb.wire,
        if (objectId != null) 'object_id': objectId,
        'summary': summary,
      };
}
