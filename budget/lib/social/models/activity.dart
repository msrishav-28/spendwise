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

  static ActivityVerb fromWire(String? v) => switch (v) {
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

  factory ActivityEvent.fromJson(Map<String, dynamic> json) => ActivityEvent(
        id: asString(json['id']),
        groupId: asStringOrNull(json['group_id']),
        actor: asString(json['actor']),
        verb: ActivityVerbWire.fromWire(asStringOrNull(json['verb'])),
        objectId: asStringOrNull(json['object_id']),
        summary: asString(json['summary']),
        createdAt: asDate(json['created_at']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (groupId != null) 'group_id': groupId,
        'actor': actor,
        'verb': verb.wire,
        if (objectId != null) 'object_id': objectId,
        'summary': summary,
      };
}
