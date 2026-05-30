import 'package:budget/database/tables.dart';
import 'package:budget/social/models/activity.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/models/group.dart';
import 'package:budget/social/models/parse.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/repository/splitEngine.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// Add a shared expense with participant selection and a split mode:
/// equal / exact / percent / shares (all backed by the tested splitEngine).
/// Paid by the current user. Adjustment/itemized + a payer picker are follow-ups.
class AddSharedExpensePage extends StatefulWidget {
  const AddSharedExpensePage({
    required this.group,
    required this.members,
    this.names = const {},
    super.key,
  });
  final SpendGroup group;
  final List<GroupMember> members;
  final Map<String, String> names;

  @override
  State<AddSharedExpensePage> createState() => _AddSharedExpensePageState();
}

// The modes exposed in the UI (splitEngine also has adjustment/itemized).
enum _Mode { equal, exact, percent, shares, adjustment }

extension on _Mode {
  String get label => switch (this) {
        _Mode.equal => "Equal",
        _Mode.exact => "Exact",
        _Mode.percent => "%",
        _Mode.shares => "Shares",
        _Mode.adjustment => "+/-",
      };
  SplitMode get splitMode => switch (this) {
        _Mode.equal => SplitMode.equal,
        _Mode.exact => SplitMode.exact,
        _Mode.percent => SplitMode.percent,
        _Mode.shares => SplitMode.shares,
        _Mode.adjustment => SplitMode.adjustment,
      };
}

class _AddSharedExpensePageState extends State<AddSharedExpensePage> {
  final _desc = TextEditingController();
  final _amount = TextEditingController();
  late final List<String> _allIds = widget.members
      .where((m) => m.isActive)
      .map((m) => m.userId)
      .toList();
  late final Set<String> _selected = {..._allIds};
  late final Map<String, TextEditingController> _value = {
    for (final id in _allIds) id: TextEditingController(),
  };
  late String _payer =
      authService.currentUserId ?? (_allIds.isNotEmpty ? _allIds.first : '');
  _Mode _mode = _Mode.equal;
  bool _busy = false;
  String? _error;

  String? get _me => authService.currentUserId;

  @override
  void dispose() {
    _desc.dispose();
    _amount.dispose();
    for (final c in _value.values) {
      c.dispose();
    }
    super.dispose();
  }

  String _label(String id) =>
      id == _me ? "You" : (widget.names[id] ?? id.substring(0, id.length < 6 ? id.length : 6));

  String get _unit => switch (_mode) {
        _Mode.exact => widget.group.defaultCurrency,
        _Mode.percent => "%",
        _Mode.shares => "shares",
        _Mode.adjustment => widget.group.defaultCurrency,
        _Mode.equal => "",
      };

  /// Compute per-user owed (minor units) for the chosen mode. Throws
  /// SplitException/FormatException on invalid input (caught by the caller).
  Map<String, int> _computeOwed(int totalMinor) {
    final ids = _selected.toList();
    switch (_mode) {
      case _Mode.equal:
        return splitEqual(totalMinor, ids);
      case _Mode.exact:
        final m = {for (final id in ids) id: moneyToMinor(double.parse(_value[id]!.text.trim()))};
        return splitExact(totalMinor, m);
      case _Mode.percent:
        final m = {for (final id in ids) id: num.parse(_value[id]!.text.trim())};
        return splitPercent(totalMinor, m);
      case _Mode.shares:
        final m = {for (final id in ids) id: num.parse(_value[id]!.text.trim())};
        return splitShares(totalMinor, m);
      case _Mode.adjustment:
        // Empty input = no adjustment (0). Splitwise semantics: each person
        // pays an equal share of (total - sum(adj)) plus their adjustment.
        final adj = <String, int>{
          for (final id in ids)
            id: moneyToMinor(double.tryParse(_value[id]!.text.trim()) ?? 0),
        };
        return splitAdjustment(totalMinor, ids, adj);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final desc = _desc.text.trim();
    final amount = double.tryParse(_amount.text.trim());
    if (desc.isEmpty || amount == null || amount <= 0) {
      setState(() => _error = "Enter a description and a valid amount.");
      return;
    }
    if (_selected.isEmpty) {
      setState(() => _error = "Select at least one participant.");
      return;
    }
    Map<String, int> owed;
    try {
      owed = _computeOwed(moneyToMinor(amount));
    } on SplitException catch (e) {
      setState(() => _error = e.message);
      return;
    } catch (_) {
      setState(() => _error = "Enter a valid number for each participant.");
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final me = _me!;
      final expense = SharedExpense(
        id: '',
        groupId: widget.group.id,
        description: desc,
        totalAmount: amount,
        currency: widget.group.defaultCurrency,
        paidBy: _payer,
        splitType: _mode.splitMode,
        expenseDate: DateTime.now(),
        createdBy: me,
      );
      final splits = [
        for (final e in owed.entries)
          ExpenseSplit(
              expenseId: '', userId: e.key, owedAmount: minorToMoney(e.value)),
      ];
      final saved = await expenseRepository.createExpense(
          expense: expense, splits: splits);

      // Append to the group's activity feed (informational; don't block on failure).
      try {
        await expenseRepository.recordActivity(
          groupId: widget.group.id,
          verb: ActivityVerb.addedExpense,
          objectId: saved.id,
          summary:
              "${saved.description} • ${saved.totalAmount.toStringAsFixed(2)} ${saved.currency}",
        );
      } catch (_) {}

      // --- Personal-ledger bridge (ADR-005, Phase 5 differentiator) ----------
      // Drop a local Cashew transaction for MY actual outflow so the shared
      // expense reflects in MY personal budgets/net worth. Tag it with the
      // shared expense's id so future edit/delete can reconcile. We only do
      // this when the current user is the payer (otherwise the money didn't
      // leave my wallet — credit/debt handling is a follow-up).
      if (_payer == _me) {
        try {
          await _materializeLocalTransaction(saved);
        } catch (e) {
          // Bridge failure must not block the shared expense itself.
          debugPrint("personal-ledger bridge failed: $e");
        }
      }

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

  /// Drop a local Cashew transaction for the payer's actual outflow, tagged
  /// with the shared expense's id (the bridge). Picks the user's first category
  /// and selected wallet — they can recategorise it later in Cashew.
  Future<void> _materializeLocalTransaction(SharedExpense saved) async {
    final cats = await database.getAllCategories();
    if (cats.isEmpty) return; // nothing to attach the transaction to
    final categoryPk = cats.first.categoryPk;
    final walletFk =
        (appStateSettings["selectedWalletPk"] as String?) ?? "0";
    final tx = Transaction(
      transactionPk: "-1", // createOrUpdateTransaction generates the real one
      name: saved.description,
      amount: -saved.totalAmount.abs(), // outflow in Cashew = negative
      note: "Shared in ${widget.group.name}",
      categoryFk: categoryPk,
      walletFk: walletFk,
      dateCreated: saved.expenseDate,
      income: false,
      paid: true,
      skipPaid: false,
      sharedExpenseId: saved.id,
    );
    await database.createOrUpdateTransaction(tx, insert: true);
  }

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: "Add expense",
      backButton: true,
      horizontalPaddingConstrained: true,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextInput(
                    labelText: "Description", controller: _desc, autoFocus: true),
                const SizedBox(height: 12),
                TextInput(
                  labelText: "Amount (${widget.group.defaultCurrency})",
                  controller: _amount,
                  numbersOnly: true,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                ),
                const SizedBox(height: 12),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: Row(
                    children: [
                      const TextFont(text: "Paid by", fontSize: 15),
                      const SizedBox(width: 12),
                      Expanded(
                        child: DropdownButton<String>(
                          isExpanded: true,
                          value: _allIds.contains(_payer)
                              ? _payer
                              : (_allIds.isNotEmpty ? _allIds.first : null),
                          items: [
                            for (final id in _allIds)
                              DropdownMenuItem(
                                  value: id, child: Text(_label(id))),
                          ],
                          onChanged: (v) =>
                              setState(() => _payer = v ?? _payer),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: SegmentedButton<_Mode>(
                    segments: [
                      for (final m in _Mode.values)
                        ButtonSegment(value: m, label: Text(m.label)),
                    ],
                    selected: {_mode},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) =>
                        setState(() => _mode = s.first),
                  ),
                ),
                const SizedBox(height: 8),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                  child: TextFont(
                    text: _mode == _Mode.equal
                        ? "Split equally among the selected members, paid by you."
                        : "Enter each person's ${_unit == '%' ? 'percentage' : _unit} (paid by you).",
                    fontSize: 13,
                    maxLines: 2,
                    textColor: Theme.of(context).colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 4),
                for (final id in _allIds) _participantRow(id),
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

  Widget _participantRow(String id) {
    final selected = _selected.contains(id);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          Checkbox(
            value: selected,
            onChanged: (v) => setState(() {
              if (v == true) {
                _selected.add(id);
              } else {
                _selected.remove(id);
              }
            }),
          ),
          Expanded(child: TextFont(text: _label(id), fontSize: 15)),
          if (selected && _mode != _Mode.equal)
            SizedBox(
              width: 96,
              child: TextField(
                controller: _value[id],
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                textAlign: TextAlign.end,
                decoration: InputDecoration(
                  isDense: true,
                  hintText: "0",
                  suffixText: _unit,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
