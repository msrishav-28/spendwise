import 'package:budget/social/models/parse.dart';

/// A recorded settle-up payment between two members. Mirrors
/// `public.settlements` (0003_social.sql). `groupId == null` for a 1:1 settle.
class Settlement {
  final String id;
  final String? groupId;
  final String fromUser;
  final String toUser;
  final double amount; // major units
  final String currency;
  final String? note;
  final DateTime settledAt;
  final String createdBy;
  final DateTime? deletedAt;

  const Settlement({
    required this.id,
    this.groupId,
    required this.fromUser,
    required this.toUser,
    required this.amount,
    required this.currency,
    this.note,
    required this.settledAt,
    required this.createdBy,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;

  factory Settlement.fromJson(Map<String, dynamic> json) {
    final int? amtMinor = json['amount_minor'] == null
        ? null
        : asNumOrNull(json['amount_minor'])?.round();
    return Settlement(
      id: asString(json['id']),
      groupId: asStringOrNull(json['group_id']),
      fromUser: asString(json['from_user']),
      toUser: asString(json['to_user']),
      amount: amtMinor != null ? minorToMoney(amtMinor) : asMoney(json['amount']),
      currency: asString(json['currency']),
      note: asStringOrNull(json['note']),
      settledAt: asDate(json['settled_at'] ?? json['created_at']),
      createdBy: asString(json['created_by']),
      deletedAt: asDateOrNull(json['deleted_at']),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        if (groupId != null) 'group_id': groupId,
        'from_user': fromUser,
        'to_user': toUser,
        'amount': amount,
        'currency': currency,
        if (note != null) 'note': note,
        'settled_at': settledAt.toUtc().toIso8601String(),
        'created_by': createdBy,
      };
}
