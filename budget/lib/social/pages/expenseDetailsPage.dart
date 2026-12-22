import 'package:budget/database/tables.dart';
import 'package:budget/social/models/expense.dart';
import 'package:budget/social/repository/authService.dart';
import 'package:budget/social/repository/social_data_source.dart';
import 'package:budget/social/repository/receipt_image_processor.dart';
import 'package:budget/social/widgets/socialScaffold.dart';
import 'package:budget/struct/databaseGlobal.dart';
import 'package:budget/struct/settings.dart';
import 'package:budget/widgets/button.dart';
import 'package:budget/widgets/framework/pageFramework.dart';
import 'package:budget/widgets/framework/popupFramework.dart';
import 'package:budget/widgets/openBottomSheet.dart';
import 'package:budget/widgets/textInput.dart';
import 'package:budget/widgets/textWidgets.dart';
import 'package:drift/drift.dart' hide Column;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

/// Tap a shared expense to see the split breakdown + comments thread.
class ExpenseDetailsPage extends StatefulWidget {
  const ExpenseDetailsPage({
    required this.expense,
    this.dataSource,
    this.names = const {},
    super.key,
  });
  final SharedExpense expense;
  final SocialDataSource? dataSource;
  final Map<String, String> names;

  @override
  State<ExpenseDetailsPage> createState() => _ExpenseDetailsPageState();
}

class _ExpenseDetailsPageState extends State<ExpenseDetailsPage> {
  bool _loading = true;
  String? _error;
  List<ExpenseSplit> _splits = [];
  List<ExpenseComment> _comments = [];
  late String _description = widget.expense.description;
  late String? _receiptPath = widget.expense.receiptUrl;
  String? _signedReceiptUrl;
  late int _version = widget.expense.version;
  bool _editing = false;
  SocialDataSource get _repo => widget.dataSource ?? defaultSocialDataSource;
  final _commentInput = TextEditingController();
  bool _posting = false;

  bool get _outlined => appStateSettings["outlinedIcons"] == true;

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
      final splits = await _repo.getSplits(widget.expense.id);
      final comments = await _repo.listComments(widget.expense.id);
      String? signed;
      if (_receiptPath != null && _receiptPath!.isNotEmpty) {
        try {
          signed = await _repo.signedReceiptUrl(_receiptPath!);
        } catch (_) {/* expired bucket / missing file → show empty state */}
      }
      if (!mounted) return;
      setState(() {
        _splits = splits;
        _comments = comments;
        _signedReceiptUrl = signed;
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
      await _repo.addComment(widget.expense.id, body);
      if (!mounted) return;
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

  Future<void> _withEditLock(Future<void> Function() edit) async {
    if (_editing) return;
    setState(() => _editing = true);
    try {
      await edit();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text("Couldn't complete the edit. Reopen this expense to refresh.")));
    } finally {
      if (mounted) setState(() => _editing = false);
    }
  }

  Future<void> _pickAndUploadReceipt() => _withEditLock(() async {
    final gid = widget.expense.groupId;
    if (gid == null) return;
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 1600);
    if (!mounted || picked == null) return;
    final processed = ReceiptImageProcessor.process(await picked.readAsBytes());
    if (!mounted) return;
    final (path, version) = await _repo.uploadReceipt(
      expenseId: widget.expense.id, groupId: gid, bytes: processed.bytes,
      contentType: processed.contentType, ext: processed.ext,
      version: _version, previousPath: _receiptPath,
    );
    if (!mounted) return;
    setState(() {
      _version = version;
      _receiptPath = path;
      _signedReceiptUrl = null;
    });
    final signed = await _repo.signedReceiptUrl(path);
    if (!mounted) return;
    setState(() => _signedReceiptUrl = signed);
  });

  Future<void> _removeReceipt() => _withEditLock(() async {
    final path = _receiptPath;
    if (path == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text("Remove receipt?"),
        content: const Text("This deletes the image."),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text("Cancel")),
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text("Remove")),
        ],
      ),
    );
    if (!mounted || ok != true) return;
    final version = await _repo.removeReceipt(
      expenseId: widget.expense.id, path: path, version: _version);
    if (!mounted) return;
    setState(() {
      _version = version;
      _receiptPath = null;
      _signedReceiptUrl = null;
    });
  });

  Future<void> _editDescription() => _withEditLock(() async {
    final controller = TextEditingController(text: _description);
    final Object? result;
    try {
      result = await openBottomSheet(
        context,
        PopupFramework(
          title: "Edit description",
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextInput(
                  labelText: "Description",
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
      // The sheet is closed by now; free the controller on every exit path.
      controller.dispose();
    }
    if (!mounted || result is! String) return;
    final newDesc = result.trim();
    if (newDesc.isEmpty || newDesc == _description) return;
    final expenseId = widget.expense.id;
    final version = await _repo.updateExpense(
        id: expenseId, description: newDesc, version: _version);
    if (mounted) {
      setState(() {
        _version = version;
        _description = newDesc;
      });
    }
    await (database.update(database.transactions)
          ..where((t) => t.sharedExpenseId.equals(expenseId)))
        .write(TransactionsCompanion(
      name: Value(newDesc),
      dateTimeModified: Value(DateTime.now()),
    ));
  });

  @override
  Widget build(BuildContext context) {
    return PageFramework(
      title: _description,
      backButton: true,
      horizontalPaddingConstrained: true,
      actions: [
        IconButton(
          tooltip: "Edit",
          onPressed: _editing ? null : _editDescription,
          icon: Icon(_outlined ? Icons.edit_outlined : Icons.edit_rounded),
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

          // Receipt
          const TextFont(
              text: "Receipt", fontSize: 18, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          if (_signedReceiptUrl != null)
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: Image.network(
                    _signedReceiptUrl!,
                    fit: BoxFit.cover,
                    errorBuilder: (_, __, ___) => Container(
                      height: 120,
                      color:
                          Theme.of(context).colorScheme.surfaceContainerHighest,
                      alignment: Alignment.center,
                      child: const TextFont(
                          text: "Couldn't load image", fontSize: 14),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed:
                          _editing ? null : _pickAndUploadReceipt,
                      icon: Icon(_outlined
                          ? Icons.swap_horiz_outlined
                          : Icons.swap_horiz_rounded),
                      label: const Text("Replace"),
                    ),
                    OutlinedButton.icon(
                      onPressed: _editing ? null : _removeReceipt,
                      icon: Icon(_outlined
                          ? Icons.delete_outline
                          : Icons.delete_rounded),
                      label: const Text("Remove"),
                    ),
                  ],
                ),
              ],
            )
          else
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Button(
                label: _editing ? "Saving…" : "Attach receipt",
                expandedLayout: false,
                onTap: _pickAndUploadReceipt,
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
