import 'package:budget/social/models/parse.dart';
import 'package:budget/social/repository/splitEngine.dart' show SplitMode;

/// A shared expense to be split among participants. Mirrors
/// `public.shared_expenses` (0003_social.sql). `groupId == null` means a 1:1
/// (non-group) expense between friends.
class SharedExpense {
  final String id;
  final String? groupId;
  final String description;
  final String? categoryEmoji;
  final double totalAmount; // major units (numeric(14,2))
  final String currency;
  final String paidBy;
  final SplitMode splitType;
  final DateTime expenseDate;
  final String? receiptUrl;
  final String createdBy;
  final DateTime? createdAt;
  final DateTime? deletedAt;

  const SharedExpense({
    required this.id,
    this.groupId,
    required this.description,
    this.categoryEmoji,
    required this.totalAmount,
    required this.currency,
    required this.paidBy,
    required this.splitType,
    required this.expenseDate,
    this.receiptUrl,
    required this.createdBy,
    this.createdAt,
    this.deletedAt,
  });

  bool get isDeleted => deletedAt != null;
  int get totalAmountMinor => moneyToMinor(totalAmount);

  factory SharedExpense.fromJson(Map<String, dynamic> json) => SharedExpense(
        id: asString(json['id']),
        groupId: asStringOrNull(json['group_id']),
        description: asString(json['description']),
        categoryEmoji: asStringOrNull(json['category_emoji']),
        totalAmount: asMoney(json['total_amount']),
        currency: asString(json['currency']),
        paidBy: asString(json['paid_by']),
        splitType: asEnum(json['split_type'], SplitMode.values, SplitMode.equal),
        expenseDate: asDate(json['expense_date']),
        receiptUrl: asStringOrNull(json['receipt_url']),
        createdBy: asString(json['created_by']),
        createdAt: asDateOrNull(json['created_at']),
        deletedAt: asDateOrNull(json['deleted_at']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        if (groupId != null) 'group_id': groupId,
        'description': description,
        if (categoryEmoji != null) 'category_emoji': categoryEmoji,
        'total_amount': totalAmount,
        'currency': currency,
        'paid_by': paidBy,
        'split_type': splitType.name,
        'expense_date': expenseDate.toUtc().toIso8601String(),
        if (receiptUrl != null) 'receipt_url': receiptUrl,
        'created_by': createdBy,
      };
}

/// One participant's share of an expense. Mirrors `public.expense_splits`.
/// Raw inputs (share/percent/exact/adjustment) are preserved so a split can be
/// edited and recomputed; [owedAmount] is the final computed share.
class ExpenseSplit {
  final String expenseId;
  final String userId;
  final double owedAmount;
  final num? shareUnits;
  final num? percent;
  final double? exactAmount;
  final double? adjustment;

  const ExpenseSplit({
    required this.expenseId,
    required this.userId,
    required this.owedAmount,
    this.shareUnits,
    this.percent,
    this.exactAmount,
    this.adjustment,
  });

  factory ExpenseSplit.fromJson(Map<String, dynamic> json) => ExpenseSplit(
        expenseId: asString(json['expense_id']),
        userId: asString(json['user_id']),
        owedAmount: asMoney(json['owed_amount']),
        shareUnits: asNumOrNull(json['share_units']),
        percent: asNumOrNull(json['percent']),
        exactAmount: asMoneyOrNull(json['exact_amount']),
        adjustment: asMoneyOrNull(json['adjustment']),
      );

  Map<String, dynamic> toJson() => {
        'expense_id': expenseId,
        'user_id': userId,
        'owed_amount': owedAmount,
        if (shareUnits != null) 'share_units': shareUnits,
        if (percent != null) 'percent': percent,
        if (exactAmount != null) 'exact_amount': exactAmount,
        if (adjustment != null) 'adjustment': adjustment,
      };
}

/// A payer of an expense (supports multiple payers). Mirrors `public.expense_payers`.
class ExpensePayer {
  final String expenseId;
  final String userId;
  final double amount;

  const ExpensePayer({
    required this.expenseId,
    required this.userId,
    required this.amount,
  });

  factory ExpensePayer.fromJson(Map<String, dynamic> json) => ExpensePayer(
        expenseId: asString(json['expense_id']),
        userId: asString(json['user_id']),
        amount: asMoney(json['amount']),
      );

  Map<String, dynamic> toJson() => {
        'expense_id': expenseId,
        'user_id': userId,
        'amount': amount,
      };
}

/// A comment on an expense. Mirrors `public.expense_comments`.
class ExpenseComment {
  final String id;
  final String expenseId;
  final String author;
  final String body;
  final DateTime? createdAt;

  const ExpenseComment({
    required this.id,
    required this.expenseId,
    required this.author,
    required this.body,
    this.createdAt,
  });

  factory ExpenseComment.fromJson(Map<String, dynamic> json) => ExpenseComment(
        id: asString(json['id']),
        expenseId: asString(json['expense_id']),
        author: asString(json['author']),
        body: asString(json['body']),
        createdAt: asDateOrNull(json['created_at']),
      );

  Map<String, dynamic> toJson() => {
        'id': id,
        'expense_id': expenseId,
        'author': author,
        'body': body,
      };
}
