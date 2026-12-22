import 'package:budget/social/sync/sync_interfaces.dart';

/// Deterministic in-memory outbox storing pending local mutations in FIFO order.
class InMemoryOutboxStore implements OutboxStore {
  final List<OutboxMutation> _items = <OutboxMutation>[];

  @override
  Future<void> clearAll() async {
    _items.clear();
  }

  @override
  Future<void> enqueue(OutboxMutation mutation) async {
    final existingIdx = _items.indexWhere(
      (item) =>
          item.entityType == mutation.entityType &&
          item.localPk == mutation.localPk,
    );
    if (existingIdx != -1) {
      // Replace superseded pending mutation for the same entity row.
      _items[existingIdx] = mutation;
      return;
    }
    _items.add(mutation);
  }

  @override
  Future<void> markAcked(String mutationId) async {
    _items.removeWhere((item) => item.mutationId == mutationId);
  }

  @override
  Future<void> markFailedAttempt(String mutationId) async {
    final idx = _items.indexWhere((item) => item.mutationId == mutationId);
    if (idx != -1) {
      _items[idx] = _items[idx].incrementRetry();
    }
  }

  @override
  Future<List<OutboxMutation>> pendingMutations() async =>
      List<OutboxMutation>.unmodifiable(_items);
}
