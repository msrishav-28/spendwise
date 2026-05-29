import 'package:budget/functions.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/parse.dart';
import 'package:budget/social/pages/addSharedExpensePage.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/balanceCalculator.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/repository/socialRepository.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// A group's detail screen: members, computed balances, and the expense list,
/// with an Add-Expense action. Settle-up + per-mode splits build on this.
class GroupDetailsPage extends StatefulWidget {
  const GroupDetailsPage({required this.group, super.key});
  final SpendGroup group;

  @override
  State<GroupDetailsPage> createState() => _GroupDetailsPageState();
}

class _GroupDetailsPageState extends State<GroupDetailsPage> {
  bool _loading = true;
  String? _error;
  List<GroupMember> _members = [];
  List<SharedExpense> _expenses = [];
  Map<String, double> _net = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;
  String? get _me => authService.currentUserId;

  String _name(String id) =>
      id == _me ? "You" : id.substring(0, id.length < 8 ? id.length : 8);

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await socialRepository.listMembers(widget.group.id);
      final expenses =
          await expenseRepository.listGroupExpenses(widget.group.id);
      final net = await _computeBalances(expenses);
      if (!mounted) return;
      setState(() {
        _members = members;
        _expenses = expenses;
        _net = net;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  /// v1 balances: single currency (group default), single payer per expense,
  /// includes settlements. All math in integer minor units via balanceCalculator.
  Future<Map<String, double>> _computeBalances(
      List<SharedExpense> expenses) async {
    final paid = <String, int>{};
    final owed = <String, int>{};
    for (final e in expenses) {
      paid[e.paidBy] = (paid[e.paidBy] ?? 0) + e.totalAmountMinor;
      for (final s in await expenseRepository.getSplits(e.id)) {
        owed[s.userId] = (owed[s.userId] ?? 0) + moneyToMinor(s.owedAmount);
      }
    }
    final sent = <String, int>{};
    final received = <String, int>{};
    for (final st in await expenseRepository.listSettlements(widget.group.id)) {
      sent[st.fromUser] = (sent[st.fromUser] ?? 0) + moneyToMinor(st.amount);
      received[st.toUser] = (received[st.toUser] ?? 0) + moneyToMinor(st.amount);
    }
    final net = computeNetBalances(
      paid: paid,
      owed: owed,
      settlementsSent: sent,
      settlementsReceived: received,
    );
    return net.map((k, v) => MapEntry(k, minorToMoney(v)));
  }

  Future<void> _addExpense() async {
    final added = await pushRoute(
      context,
      AddSharedExpensePage(group: widget.group, members: _members),
    );
    if (added == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.group.defaultCurrency;
    return PageFramework(
      title: widget.group.name,
      backButton: true,
      actions: [
        IconButton(
          tooltip: "Add expense",
          onPressed: _loading ? null : _addExpense,
          icon: Icon(_outlined ? Icons.add_outlined : Icons.add_rounded),
        ),
      ],
      slivers: [
        SliverToBoxAdapter(
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                )
              : _error != null
                  ? SocialMessage(
                      text: "Couldn't load this group.\n$_error",
                      action: Button(
                          label: "Retry",
                          expandedLayout: false,
                          onTap: _load),
                    )
                  : _content(cur),
        ),
      ],
    );
  }

  Widget _content(String cur) {
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TextFont(
              text: "Balances", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (_net.values.every((v) => v.abs() < 0.005))
            TextFont(
              text: "Everyone's settled up.",
              fontSize: 14,
              textColor: Theme.of(context).colorScheme.outline,
            )
          else
            for (final e in _net.entries)
              if (e.value.abs() >= 0.005)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: TextFont(text: _name(e.key), fontSize: 15),
                  trailing: TextFont(
                    text: e.value > 0
                        ? "is owed ${e.value.toStringAsFixed(2)} $cur"
                        : "owes ${(-e.value).toStringAsFixed(2)} $cur",
                    fontSize: 14,
                    textColor: e.value > 0 ? Colors.green : Colors.red,
                  ),
                ),
          const SizedBox(height: 24),
          const TextFont(
              text: "Expenses", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (_expenses.isEmpty)
            TextFont(
              text: "No expenses yet. Tap + to add one.",
              fontSize: 14,
              textColor: Theme.of(context).colorScheme.outline,
            )
          else
            for (final x in _expenses)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Text(x.categoryEmoji ?? "🧾",
                    style: const TextStyle(fontSize: 22)),
                title: TextFont(text: x.description, fontSize: 15),
                subtitle:
                    TextFont(text: "paid by ${_name(x.paidBy)}", fontSize: 12),
                trailing: TextFont(
                  text: "${x.totalAmount.toStringAsFixed(2)} ${x.currency}",
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
          const SizedBox(height: 12),
          Center(
            child: Button(
              label: "Add expense",
              expandedLayout: false,
              onTap: _addExpense,
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }
}
