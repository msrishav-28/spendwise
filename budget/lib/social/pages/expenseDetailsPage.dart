import 'package:budget/social/models/expense.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/expenseRepository.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:flutter/material.dart';

/// Tap a shared expense to see the split breakdown + comments thread.
class ExpenseDetailsPage extends StatefulWidget {
  const ExpenseDetailsPage({
    required this.expense,
    this.names = const {},
    super.key,
  });
  final SharedExpense expense;
  final Map<String, String> names;

  @override
  State<ExpenseDetailsPage> createState() => _ExpenseDetailsPageState();
}

class _ExpenseDetailsPageState extends State<ExpenseDetailsPage> {
  bool _loading = true;
  String? _error;
  List<ExpenseSplit> _splits = [];
  List<ExpenseComment> _comments = [];
  final _commentInput = TextEditingController();
  bool _posting = false;

  String? get _me => authService.currentUserId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _commentInput.dispose();
    super.dispose();
  }

  String _name(String id) {
    if (id == _me) return "You";
    return widget.names[id] ??
        id.substring(0, id.length < 8 ? id.length : 8);
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final splits = await expenseRepository.getSplits(widget.expense.id);
      final comments = await expenseRepository.listComments(widget.expense.id);
      if (!mounted) return;
      setState(() {
        _splits = splits;
        _comments = comments;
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

  Future<void> _postComment() async {
    final body = _commentInput.text.trim();
    if (_posting || body.isEmpty) return;
    setState(() => _posting = true);
    try {
      await expenseRepository.addComment(widget.expense.id, body);
      _commentInput.clear();
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text("Couldn't post comment: $e")));
      }
    } finally {
      if (mounted) setState(() => _posting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final x = widget.expense;
    return PageFramework(
      title: x.description,
      backButton: true,
      horizontalPaddingConstrained: true,
      slivers: [
        SliverToBoxAdapter(
          child: _loading
              ? const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                )
              : _error != null
                  ? SocialMessage(
                      text: "Couldn't load this expense.\n$_error",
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
    final x = widget.expense;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: total + paid-by
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(x.categoryEmoji ?? "🧾",
                  style: const TextStyle(fontSize: 36)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFont(
                      text:
                          "${x.totalAmount.toStringAsFixed(2)} ${x.currency}",
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                    ),
                    const SizedBox(height: 2),
                    TextFont(
                        text: "paid by ${_name(x.paidBy)}",
                        fontSize: 13,
                        textColor: Theme.of(context).colorScheme.outline),
                    TextFont(
                      text: "${_dateLine(x.expenseDate)} • split ${x.splitType.name}",
                      fontSize: 12,
                      textColor: Theme.of(context).colorScheme.outline,
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),

          // Split breakdown
          const TextFont(
              text: "Split", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (_splits.isEmpty)
            TextFont(
              text: "No splits recorded.",
              fontSize: 14,
              textColor: Theme.of(context).colorScheme.outline,
            )
          else
            for (final s in _splits)
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: TextFont(text: _name(s.userId), fontSize: 15),
                trailing: TextFont(
                  text: "${s.owedAmount.toStringAsFixed(2)} ${x.currency}",
                  fontSize: 14,
                  fontWeight: FontWeight.bold,
                ),
              ),
          const SizedBox(height: 24),

          // Comments
          const TextFont(
              text: "Comments", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (_comments.isEmpty)
            TextFont(
              text: "No comments yet. Say something.",
              fontSize: 14,
              textColor: Theme.of(context).colorScheme.outline,
            )
          else
            for (final c in _comments)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                            child: TextFont(
                                text: _name(c.author),
                                fontSize: 13,
                                fontWeight: FontWeight.bold)),
                        if (c.createdAt != null)
                          TextFont(
                            text: _dateLine(c.createdAt!),
                            fontSize: 11,
                            textColor: Theme.of(context).colorScheme.outline,
                          ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    TextFont(text: c.body, fontSize: 14, maxLines: 8),
                  ],
                ),
              ),
          const SizedBox(height: 12),

          // Comment input
          TextInput(
            labelText: "Add a comment",
            controller: _commentInput,
            onSubmitted: (_) => _postComment(),
            maxLines: 3,
            minLines: 1,
          ),
          const SizedBox(height: 8),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Button(
              label: _posting ? "Posting…" : "Post comment",
              expandedLayout: true,
              onTap: () => _postComment(),
            ),
          ),
          const SizedBox(height: 40),
        ],
      ),
    );
  }

  String _dateLine(DateTime dt) {
    final l = dt.toLocal();
    return "${l.year}-${l.month.toString().padLeft(2, '0')}-${l.day.toString().padLeft(2, '0')}";
  }
}
