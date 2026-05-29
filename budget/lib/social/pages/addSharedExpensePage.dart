import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/parse.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/repository/splitEngine.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// v1: add a shared expense split **equally** among all active group members,
/// paid by the current user. Other split modes (exact/percent/shares/adjustment)
/// and a payer picker build on this (splitEngine already supports them).
class AddSharedExpensePage extends StatefulWidget {
  const AddSharedExpensePage(
      {required this.group, required this.members, super.key});
  final SpendGroup group;
  final List<GroupMember> members;

  @override
  State<AddSharedExpensePage> createState() => _AddSharedExpensePageState();
}

class _AddSharedExpensePageState extends State<AddSharedExpensePage> {
  final _desc = TextEditingController();
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _desc.dispose();
    _amount.dispose();
    super.dispose();
  }

  List<String> get _memberIds =>
      widget.members.where((m) => m.isActive).map((m) => m.userId).toList();

  Future<void> _save() async {
    if (_busy) return;
    final desc = _desc.text.trim();
    final amount = double.tryParse(_amount.text.trim());
    if (desc.isEmpty || amount == null || amount <= 0) {
      setState(() => _error = "Enter a description and a valid amount.");
      return;
    }
    final ids = _memberIds;
    if (ids.isEmpty) {
      setState(() => _error = "This group has no members to split with.");
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final me = authService.currentUserId!;
      final owed = splitEqual(moneyToMinor(amount), ids); // exact-sum guaranteed
      final expense = SharedExpense(
        id: '',
        groupId: widget.group.id,
        description: desc,
        totalAmount: amount,
        currency: widget.group.defaultCurrency,
        paidBy: me,
        splitType: SplitMode.equal,
        expenseDate: DateTime.now(),
        createdBy: me,
      );
      final splits = [
        for (final e in owed.entries)
          ExpenseSplit(
              expenseId: '',
              userId: e.key,
              owedAmount: minorToMoney(e.value)),
      ];
      await expenseRepository.createExpense(expense: expense, splits: splits);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = e.toString();
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final n = _memberIds.length;
    return PageFramework(
      title: "Add expense",
      backButton: true,
      horizontalPaddingConstrained: true,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Column(
              children: [
                TextInput(
                  labelText: "Description",
                  controller: _desc,
                  autoFocus: true,
                ),
                const SizedBox(height: 12),
                TextInput(
                  labelText: "Amount (${widget.group.defaultCurrency})",
                  controller: _amount,
                  numbersOnly: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: 14),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: TextFont(
                    text: "Split equally among $n "
                        "member${n == 1 ? '' : 's'}, paid by you.",
                    fontSize: 14,
                    maxLines: 2,
                  ),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
                    child: TextFont(
                      text: _error!,
                      fontSize: 14,
                      maxLines: 4,
                      textColor: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 13),
                  child: Button(
                    label: _busy ? "Saving…" : "Add expense",
                    expandedLayout: true,
                    onTap: () => _save(),
                  ),
                ),
                const SizedBox(height: 40),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
