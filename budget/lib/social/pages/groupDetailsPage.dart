import 'package:budget/database/tables.dart';
import 'package:budget/functions.dart';
import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/parse.dart';
import 'package:budget/social/pages/addSharedExpensePage.dart';
import 'package:budget/social/pages/expenseDetailsPage.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/balanceCalculator.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/repository/socialRepository.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// Group detail: members, computed balances, expense list, Add-Expense, and
/// Settle-up. Per-mode splits + the personal-ledger bridge build on this.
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
  List<Transfer> _transfers = [];
  List<ActivityEvent> _activity = [];
  Map<String, String> _names = {};
  late String _groupName = widget.group.name;

  @override
  void initState() {
    super.initState();
    _load();
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;
  String? get _me => authService.currentUserId;

  String _name(String id) {
    if (id == _me) return "You";
    return _names[id] ?? id.substring(0, id.length < 8 ? id.length : 8);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final members = await socialRepository.listMembers(widget.group.id);
      final ids = members.map((m) => m.userId).toList();
      final profiles = await socialRepository.getProfiles(ids);
      final expenses =
          await expenseRepository.listGroupExpenses(widget.group.id);
      final netMinor = await _computeBalances(expenses);
      final activity =
          await expenseRepository.listGroupActivity(widget.group.id, limit: 25);
      if (!mounted) return;
      setState(() {
        _members = members;
        _names = {for (final p in profiles) p.id: p.displayName};
        _expenses = expenses;
        _net = netMinor.map((k, v) => MapEntry(k, minorToMoney(v)));
        _transfers = simplifyDebts(netMinor);
        _activity = activity;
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

  Future<Map<String, int>> _computeBalances(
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
    return computeNetBalances(
        paid: paid, owed: owed, settlementsSent: sent, settlementsReceived: received);
  }

  Future<void> _addExpense() async {
    final added = await pushRoute(
      context,
      AddSharedExpensePage(
          group: widget.group, members: _members, names: _names),
    );
    if (added == true) _load();
  }

  Future<void> _deleteExpense(SharedExpense expense) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Delete expense?"),
        content: Text(
            "Remove '${expense.description}' from the group and the linked personal transaction?"),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text("Cancel")),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text("Delete")),
        ],
      ),
    );
    if (confirm != true) return;
    try {
      // Bridge cleanup: delete any local Cashew transactions linked to this
      // shared expense (deleteTransaction generates a DeleteLog so personal
      // sync picks it up on other devices).
      final linked = await (database.select(database.transactions)
            ..where((t) => t.sharedExpenseId.equals(expense.id)))
          .get();
      for (final t in linked) {
        await database.deleteTransaction(t.transactionPk);
      }
      await expenseRepository.deleteExpense(expense.id);
      try {
        await expenseRepository.recordActivity(
          groupId: widget.group.id,
          verb: ActivityVerb.deletedExpense,
          objectId: expense.id,
          summary: expense.description,
        );
      } catch (_) {/* activity is informational */}
      if (mounted) _load();
    } catch (e) {
      debugPrint("Delete shared expense failed: $e");
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't delete: $e")));
      }
    }
  }

  Future<void> _renameGroup() async {
    final controller = TextEditingController(text: _groupName);
    final result = await openBottomSheet(
      context,
      PopupFramework(
        title: "Rename group",
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextInput(
                labelText: "Group name",
                controller: controller,
                autoFocus: true),
            const SizedBox(height: 16),
            Button(
              label: "Save",
              expandedLayout: true,
              onTap: () =>
                  Navigator.of(context).pop(controller.text.trim()),
            ),
          ],
        ),
      ),
    );
    if (result is! String) return;
    final newName = result.trim();
    if (newName.isEmpty || newName == _groupName) return;
    try {
      await socialRepository.updateGroup(id: widget.group.id, name: newName);
      if (mounted) setState(() => _groupName = newName);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't rename: $e")));
      }
    }
  }

  Future<void> _settleUp() async {
    final others = _members
        .where((m) => m.isActive && m.userId != _me)
        .map((m) => m.userId)
        .toList();
    if (others.isEmpty) return;
    final done = await openBottomSheet(
      context,
      PopupFramework(
        title: "Settle up",
        child: _SettleUpForm(
          group: widget.group,
          payeeIds: others,
          nameFor: _name,
        ),
      ),
    );
    if (done == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final cur = widget.group.defaultCurrency;
    return PageFramework(
      title: _groupName,
      backButton: true,
      horizontalPaddingConstrained: true,
      actions: [
        IconButton(
          tooltip: "Rename group",
          onPressed: _loading ? null : _renameGroup,
          icon: Icon(_outlined ? Icons.edit_outlined : Icons.edit_rounded),
        ),
        IconButton(
          tooltip: "Settle up",
          onPressed: _loading ? null : _settleUp,
          icon: Icon(_outlined
              ? Icons.handshake_outlined
              : Icons.handshake_rounded),
        ),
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
          if (_transfers.isNotEmpty) ...[
            const TextFont(
                text: "Suggested settle-ups",
                fontSize: 18,
                fontWeight: FontWeight.bold),
            const SizedBox(height: 4),
            for (final t in _transfers)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(_outlined
                    ? Icons.arrow_forward_outlined
                    : Icons.arrow_forward_rounded),
                title: TextFont(
                    text: "${_name(t.from)} pays ${_name(t.to)}",
                    fontSize: 14),
                trailing: TextFont(
                  text:
                      "${minorToMoney(t.amountMinor).toStringAsFixed(2)} $cur",
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
            const SizedBox(height: 24),
          ],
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
                onTap: () async {
                  await pushRoute(
                      context,
                      ExpenseDetailsPage(expense: x, names: _names));
                  if (mounted) _load();
                },
                onLongPress: () => _deleteExpense(x),
              ),
          const SizedBox(height: 12),
          Center(
            child: Button(
              label: "Add expense",
              expandedLayout: false,
              onTap: _addExpense,
            ),
          ),
          const SizedBox(height: 24),
          const TextFont(
              text: "Activity", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (_activity.isEmpty)
            TextFont(
              text: "No activity yet.",
              fontSize: 14,
              textColor: Theme.of(context).colorScheme.outline,
            )
          else
            for (final a in _activity)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: TextFont(
                    text: "${_name(a.actor)} ${_verbText(a.verb)}",
                    fontSize: 14),
                subtitle: TextFont(text: a.summary, fontSize: 12, maxLines: 2),
                trailing: TextFont(
                  text: _relativeTime(a.createdAt),
                  fontSize: 11,
                  textColor: Theme.of(context).colorScheme.outline,
                ),
              ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  String _verbText(ActivityVerb v) => switch (v) {
        ActivityVerb.addedExpense => "added an expense",
        ActivityVerb.editedExpense => "edited an expense",
        ActivityVerb.deletedExpense => "deleted an expense",
        ActivityVerb.settled => "settled up",
        ActivityVerb.commented => "commented",
        ActivityVerb.joined => "joined the group",
        ActivityVerb.unknown => "did something",
      };

  String _relativeTime(DateTime dt) {
    final d = DateTime.now().toUtc().difference(dt.toUtc());
    if (d.inMinutes < 1) return "just now";
    if (d.inHours < 1) return "${d.inMinutes}m ago";
    if (d.inDays < 1) return "${d.inHours}h ago";
    if (d.inDays < 30) return "${d.inDays}d ago";
    return "${(d.inDays / 30).floor()}mo ago";
  }
}

/// Record a settle-up payment: the current user pays a chosen member.
class _SettleUpForm extends StatefulWidget {
  const _SettleUpForm({
    required this.group,
    required this.payeeIds,
    required this.nameFor,
  });
  final SpendGroup group;
  final List<String> payeeIds;
  final String Function(String) nameFor;

  @override
  State<_SettleUpForm> createState() => _SettleUpFormState();
}

class _SettleUpFormState extends State<_SettleUpForm> {
  late String _payee = widget.payeeIds.first;
  final _amount = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
    final amount = double.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      setState(() => _error = "Enter a valid amount.");
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await expenseRepository.settleUp(
        groupId: widget.group.id,
        fromUser: authService.currentUserId!,
        toUser: _payee,
        amount: amount,
        currency: widget.group.defaultCurrency,
      );
      try {
        await expenseRepository.recordActivity(
          groupId: widget.group.id,
          verb: ActivityVerb.settled,
          summary:
              "Paid ${widget.nameFor(_payee)} ${amount.toStringAsFixed(2)} ${widget.group.defaultCurrency}",
        );
      } catch (_) {}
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Row(
            children: [
              const TextFont(text: "You pay", fontSize: 15),
              const SizedBox(width: 12),
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: _payee,
                  items: [
                    for (final id in widget.payeeIds)
                      DropdownMenuItem(
                          value: id, child: Text(widget.nameFor(id))),
                  ],
                  onChanged: (v) => setState(() => _payee = v ?? _payee),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        TextInput(
          labelText: "Amount (${widget.group.defaultCurrency})",
          controller: _amount,
          numbersOnly: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 0),
            child: TextFont(
              text: _error!,
              fontSize: 14,
              maxLines: 3,
              textColor: Theme.of(context).colorScheme.error,
            ),
          ),
        const SizedBox(height: 16),
        Button(
          label: _busy ? "Saving…" : "Record payment",
          expandedLayout: true,
          onTap: () => _save(),
        ),
      ],
    );
  }
}
