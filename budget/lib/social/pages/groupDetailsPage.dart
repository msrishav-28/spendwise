import 'dart:async';

import 'package:budget/functions.dart';
import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/parse.dart';
import 'package:budget/social/models/profile.dart';
import 'package:budget/social/pages/addSharedExpensePage.dart';
import 'package:budget/social/pages/expenseDetailsPage.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/balanceCalculator.dart';
import 'package:budget/social/repository/social_data_source.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

/// Group detail: members/invites, per-currency server balances, expense list,
/// Realtime active-group subscription, Add-Expense, and Settle-up.
class GroupDetailsPage extends StatefulWidget {
  const GroupDetailsPage({
    required this.group,
    this.dataSource,
    this.currentUserId,
    super.key,
  });

  final SpendGroup group;
  final SocialDataSource? dataSource;
  final String? currentUserId;

  @override
  State<GroupDetailsPage> createState() => _GroupDetailsPageState();
}

class _GroupDetailsPageState extends State<GroupDetailsPage> {
  bool _loading = true;
  String? _error;
  List<GroupMember> _members = <GroupMember>[];
  List<SharedExpense> _expenses = <SharedExpense>[];
  Map<String, Map<String, double>> _netByCurrency =
      <String, Map<String, double>>{};
  Map<String, List<Transfer>> _transfersByCurrency =
      <String, List<Transfer>>{};
  List<ActivityEvent> _activity = <ActivityEvent>[];
  Map<String, String> _names = <String, String>{};
  late String _groupName = widget.group.name;
  StreamSubscription<List<SharedExpense>>? _realtimeSub;

  SocialDataSource get _repo => widget.dataSource ?? defaultSocialDataSource;

  @override
  void initState() {
    super.initState();
    _load();
    _subscribeRealtime();
  }

  @override
  void dispose() {
    _realtimeSub?.cancel();
    super.dispose();
  }

  void _subscribeRealtime() {
    _realtimeSub?.cancel();
    _realtimeSub = _repo.watchGroupExpenses(widget.group.id).listen(
      (List<SharedExpense> liveExpenses) {
        if (!mounted) return;
        setState(() {
          _expenses = liveExpenses;
        });
        _refreshServerBalances();
      },
      onError: (_) {},
    );
  }

  bool get _outlined => appStateSettings["outlinedIcons"] == true;
  String? get _me => widget.currentUserId ?? authService.currentUserId;

  String _name(String id) {
    if (id == _me) return "You";
    return _names[id] ?? id.substring(0, id.length < 8 ? id.length : 8);
  }

  Map<String, Map<String, int>> _groupBalancesByCurrency(
    List<GroupBalanceEntry> rows,
  ) {
    final Map<String, Map<String, int>> grouped = <String, Map<String, int>>{};
    for (final GroupBalanceEntry row in rows) {
      if (row.balanceMinor == 0) continue;
      final Map<String, int> byUser =
          grouped.putIfAbsent(row.currency, () => <String, int>{});
      byUser[row.userId] = (byUser[row.userId] ?? 0) + row.balanceMinor;
    }
    return grouped;
  }

  Future<void> _refreshServerBalances() async {
    try {
      final List<GroupBalanceEntry> entries =
          await _repo.getGroupBalances(widget.group.id);
      if (!mounted) return;
      final Map<String, Map<String, int>> grouped =
          _groupBalancesByCurrency(entries);
      setState(() {
        _netByCurrency = grouped.map(
          (String currency, Map<String, int> map) => MapEntry(
            currency,
            map.map((String uid, int minor) => MapEntry(uid, minorToMoney(minor))),
          ),
        );
        _transfersByCurrency = grouped.map(
          (String currency, Map<String, int> map) => MapEntry(
            currency,
            simplifyDebts(map),
          ),
        );
      });
    } catch (_) {}
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final List<GroupMember> members = await _repo.listMembers(widget.group.id);
      final List<String> ids = members.map((m) => m.userId).toList();
      final List<Profile> profiles = await _repo.getProfiles(ids);
      final List<SharedExpense> expenses =
          await _repo.listGroupExpenses(widget.group.id);
      final List<GroupBalanceEntry> balanceRows =
          await _repo.getGroupBalances(widget.group.id);
      final List<ActivityEvent> activity =
          await _repo.listGroupActivity(widget.group.id, limit: 25);
      final Map<String, Map<String, int>> grouped =
          _groupBalancesByCurrency(balanceRows);
      if (!mounted) return;
      setState(() {
        _members = members;
        _names = {for (final p in profiles) p.id: p.displayName};
        _expenses = expenses;
        _netByCurrency = grouped.map(
          (String cur, Map<String, int> map) => MapEntry(
            cur,
            map.map((String uid, int minor) => MapEntry(uid, minorToMoney(minor))),
          ),
        );
        _transfersByCurrency = grouped.map(
          (String cur, Map<String, int> map) => MapEntry(
            cur,
            simplifyDebts(map),
          ),
        );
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

  Future<void> _addExpense() async {
    final added = await pushRoute(
      context,
      AddSharedExpensePage(
        group: widget.group,
        members: _members,
        names: _names,
        dataSource: widget.dataSource,
      ),
    );
    if (added == true && mounted) _load();
  }

  /// Remote-first delete (`F-012`): delete server expense before removing local bridge row.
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
      await _repo.deleteExpense(expense.id, version: expense.version);
      final linked = await (database.select(database.transactions)
            ..where((t) => t.sharedExpenseId.equals(expense.id)))
          .get();
      for (final t in linked) {
        await database.deleteTransaction(t.transactionPk);
      }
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
    final TextEditingController controller =
        TextEditingController(text: _groupName);
    final Object? result;
    try {
      result = await openBottomSheet(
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
    } finally {
      controller.dispose();
    }
    if (result is! String) return;
    final newName = result.trim();
    if (newName.isEmpty || newName == _groupName) return;
    try {
      await _repo.updateGroup(id: widget.group.id, name: newName);
      if (mounted) setState(() => _groupName = newName);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't rename: $e")));
      }
    }
  }

  Future<void> _addMember() async {
    final TextEditingController handleController = TextEditingController();
    bool busy = false;
    String? err;
    try {
      await openBottomSheet(
        context,
        PopupFramework(
          title: "Add member",
          child: StatefulBuilder(
            builder: (BuildContext ctx, StateSetter setSheetState) {
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextInput(
                    labelText: "User handle",
                    controller: handleController,
                    autoFocus: true,
                  ),
                  if (err != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: TextFont(
                        text: err!,
                        fontSize: 13,
                        textColor: Theme.of(ctx).colorScheme.error,
                        maxLines: 3,
                      ),
                    ),
                  const SizedBox(height: 16),
                  Button(
                    label: busy ? "Adding…" : "Add to group",
                    expandedLayout: true,
                    onTap: () async {
                      if (busy) return;
                      final String handle = handleController.text.trim();
                      if (handle.isEmpty) return;
                      setSheetState(() {
                        busy = true;
                        err = null;
                      });
                      try {
                        final Profile? p =
                            await _repo.findProfileByHandle(handle);
                        if (p == null) {
                          setSheetState(() {
                            busy = false;
                            err = "No active user found for '@$handle'.";
                          });
                          return;
                        }
                        await _repo.addMember(widget.group.id, p.id);
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (e) {
                        setSheetState(() {
                          busy = false;
                          err = e.toString();
                        });
                      }
                    },
                  ),
                ],
              );
            },
          ),
        ),
      );
      if (mounted) _load();
    } finally {
      handleController.dispose();
    }
  }

  Future<void> _createInvite() async {
    try {
      final String token = await _repo.createGroupInvite(widget.group.id);
      await Clipboard.setData(ClipboardData(text: token));
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (BuildContext ctx) => AlertDialog(
          title: const Text("Invite code created"),
          content: SelectableText(
            "$token\n\nCopied to clipboard. Share this code with someone to join this group.",
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text("Done"),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't create invite: $e")),
        );
      }
    }
  }

  Future<void> _removeOrLeaveMember(String userId) async {
    final bool isSelf = userId == _me;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: Text(isSelf ? "Leave group?" : "Remove member?"),
        content: Text(
          isSelf
              ? "Members can only leave once their balances in this group are settled and another owner remains."
              : "Remove ${_name(userId)} from this group?",
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text("Cancel"),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(isSelf ? "Leave" : "Remove"),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await _repo.removeOrLeaveGroup(widget.group.id, userId);
      if (!mounted) return;
      if (isSelf) {
        Navigator.of(context).pop(true);
      } else {
        _load();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text("Couldn't update membership: $e")),
        );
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
          dataSource: _repo,
          currentUserId: _me,
        ),
      ),
    );
    if (done == true && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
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
                  : _content(),
        ),
      ],
    );
  }

  Widget _content() {
    final List<String> currencies = _netByCurrency.keys.toList()..sort();
    final List<GroupMember> activeMembers =
        _members.where((GroupMember m) => m.isActive).toList();
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const TextFont(
              text: "Balances", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (currencies.isEmpty)
            TextFont(
              text: "Everyone's settled up.",
              fontSize: 14,
              textColor: Theme.of(context).colorScheme.outline,
            )
          else
            for (final String cur in currencies) ...[
              if (currencies.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 8, bottom: 2),
                  child: TextFont(
                    text: cur,
                    fontSize: 13,
                    fontWeight: FontWeight.bold,
                    textColor: Theme.of(context).colorScheme.primary,
                  ),
                ),
              for (final MapEntry<String, double> e
                  in (_netByCurrency[cur] ?? const <String, double>{}).entries)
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
              for (final Transfer t
                  in (_transfersByCurrency[cur] ?? const <Transfer>[]))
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
            ],
          const SizedBox(height: 24),
          Row(
            children: [
              const Expanded(
                child: TextFont(
                    text: "Members", fontSize: 18, fontWeight: FontWeight.bold),
              ),
              TextButton.icon(
                onPressed: _addMember,
                icon: const Icon(Icons.person_add_alt_rounded, size: 18),
                label: const Text("Add"),
              ),
              TextButton.icon(
                onPressed: _createInvite,
                icon: const Icon(Icons.link_rounded, size: 18),
                label: const Text("Invite"),
              ),
            ],
          ),
          for (final GroupMember m in activeMembers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: TextFont(text: _name(m.userId), fontSize: 15),
              subtitle: TextFont(text: m.role.name, fontSize: 12),
              trailing: TextButton(
                onPressed: () => _removeOrLeaveMember(m.userId),
                child: Text(m.userId == _me ? "Leave" : "Remove"),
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
    required this.dataSource,
    required this.currentUserId,
  });
  final SpendGroup group;
  final List<String> payeeIds;
  final String Function(String) nameFor;
  final SocialDataSource dataSource;
  final String? currentUserId;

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
    if (amount == null || !amount.isFinite || amount <= 0) {
      setState(() => _error = "Enter a valid amount.");
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.dataSource.settleUp(
        groupId: widget.group.id,
        fromUser: widget.currentUserId ?? authService.currentUserId!,
        toUser: _payee,
        amount: amount,
        currency: widget.group.defaultCurrency,
      );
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
