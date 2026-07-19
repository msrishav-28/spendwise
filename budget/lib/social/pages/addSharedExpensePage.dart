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
enum _Mode { equal, exact, percent, shares, adjustment, itemized }

extension on _Mode {
  String get label => switch (this) {
        _Mode.equal => "Equal",
        _Mode.exact => "Exact",
        _Mode.percent => "%",
        _Mode.shares => "Shares",
        _Mode.adjustment => "+/-",
        _Mode.itemized => "Items",
      };
  SplitMode get splitMode => switch (this) {
        _Mode.equal => SplitMode.equal,
        _Mode.exact => SplitMode.exact,
        _Mode.percent => SplitMode.percent,
        _Mode.shares => SplitMode.shares,
        _Mode.adjustment => SplitMode.adjustment,
        _Mode.itemized => SplitMode.itemized,
      };
}

/// One row in itemized mode: description + amount, split equally among the
/// currently-selected participants. Total expense = sum of line amounts.
class _LineItem {
  final TextEditingController desc = TextEditingController();
  final TextEditingController amount = TextEditingController();
  void dispose() {
    desc.dispose();
    amount.dispose();
  }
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
  // Itemized mode lines (description + amount). Start with one empty row so
  // the section isn't blank when the user first switches into itemized.
  final List<_LineItem> _items = [_LineItem()];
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
    for (final i in _items) {
      i.dispose();
    }
    super.dispose();
  }

  /// Sum of all line-item amounts (itemized mode). Bad entries count as 0.
  double get _itemizedTotal => _items.fold<double>(
      0, (sum, i) => sum + (double.tryParse(i.amount.text.trim()) ?? 0));

  String _label(String id) =>
      id == _me ? "You" : (widget.names[id] ?? id.substring(0, id.length < 6 ? id.length : 6));

  String get _unit => switch (_mode) {
        _Mode.exact => widget.group.defaultCurrency,
        _Mode.percent => "%",
        _Mode.shares => "shares",
        _Mode.adjustment => widget.group.defaultCurrency,
        _Mode.equal => "",
        _Mode.itemized => "",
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
      case _Mode.itemized:
        // Each line item is split equally among the *currently-selected*
        // participants; combineLineItems sums the per-line maps into final owed.
        // totalMinor is ignored here — we trust the per-line breakdown.
        final lines = <Map<String, int>>[];
        for (final item in _items) {
          final amt = double.tryParse(item.amount.text.trim()) ?? 0;
          if (amt <= 0) continue;
          lines.add(splitEqual(moneyToMinor(amt), ids));
        }
        if (lines.isEmpty) {
          throw SplitException("Add at least one line item with an amount.");
        }
        return combineLineItems(lines);
    }
  }

  Future<void> _save() async {
    if (_busy) return;
    final desc = _desc.text.trim();
    // In itemized mode the total is the sum of the line items; the manual
    // Amount field is ignored (and visually hidden below).
    final double amount;
    if (_mode == _Mode.itemized) {
      final t = _itemizedTotal;
      if (desc.isEmpty || t <= 0) {
        setState(() => _error =
            "Enter a description and at least one line item with an amount.");
        return;
      }
      amount = t;
    } else {
      final parsed = double.tryParse(_amount.text.trim());
      if (desc.isEmpty || parsed == null || parsed <= 0) {
        setState(() => _error = "Enter a description and a valid amount.");
        return;
      }
      amount = parsed;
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
    if (cats.isEmpty) {
      // Cashew seeds default categories at first boot, so this is effectively
      // unreachable. If it ever happens, fail loudly (the caller logs it) rather
      // than silently skipping the bridge and leaving the ledger out of sync.
      throw StateError(
          'No local category to attach the shared-expense transaction to.');
    }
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
                if (_mode != _Mode.itemized) ...[
                  TextInput(
                    labelText: "Amount (${widget.group.defaultCurrency})",
                    controller: _amount,
                    numbersOnly: true,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                  ),
                  const SizedBox(height: 12),
                ],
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
                        ? "Split equally among the selected members."
                        : _mode == _Mode.itemized
                            ? "Add line items; each is split equally among the selected members. Total = sum of items."
                            : "Enter each person's ${_unit == '%' ? 'percentage' : _unit}.",
                    fontSize: 13,
                    maxLines: 2,
                    textColor: Theme.of(context).colorScheme.outline,
                  ),
                ),
                const SizedBox(height: 4),
                if (_mode == _Mode.itemized) ..._buildItemizedSection(),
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
          if (selected && _mode != _Mode.equal && _mode != _Mode.itemized)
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

  /// Itemized mode: list of line-item rows + Add-item button + live total.
  /// Returns a flat list of widgets so we can splice it into the page Column.
  List<Widget> _buildItemizedSection() {
    final currency = widget.group.defaultCurrency;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(18, 8, 18, 4),
        child: Row(
          children: [
            const Expanded(
              child: TextFont(
                  text: "Line items", fontSize: 15, fontWeight: FontWeight.bold),
            ),
            TextFont(
              text:
                  "Total: ${_itemizedTotal.toStringAsFixed(2)} $currency",
              fontSize: 13,
              textColor: Theme.of(context).colorScheme.outline,
            ),
          ],
        ),
      ),
      for (int i = 0; i < _items.length; i++)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 2),
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: TextField(
                  controller: _items[i].desc,
                  decoration: const InputDecoration(
                      isDense: true, hintText: "Item"),
                ),
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _items[i].amount,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  textAlign: TextAlign.end,
                  // Trigger a rebuild so the running total updates as you type.
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    isDense: true,
                    hintText: "0",
                    suffixText: currency,
                  ),
                ),
              ),
              IconButton(
                tooltip: "Remove",
                onPressed: _items.length <= 1
                    ? null
                    : () => setState(() {
                          _items.removeAt(i).dispose();
                        }),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
        child: Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: () => setState(() => _items.add(_LineItem())),
            icon: const Icon(Icons.add_rounded),
            label: const Text("Add item"),
          ),
        ),
      ),
    ];
  }
}
