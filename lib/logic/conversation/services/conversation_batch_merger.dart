import '../../../data/models/conversation.dart';

/// Merges realtime updates with one ID lookup per existing conversation.
class ConversationBatchMerger {
  static List<Conversation> merge({
    required List<Conversation> current,
    required Map<int, Conversation> updates,
    required Set<int> moveToTopIds,
  }) {
    if (updates.isEmpty) return current;

    final currentIds = current.map((conversation) => conversation.id).toSet();
    final movedToTop =
        updates.entries
            .where((entry) => moveToTopIds.contains(entry.key))
            .map((entry) => entry.value)
            .toList()
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

    final remaining = <Conversation>[
      for (final conversation in current)
        if (!moveToTopIds.contains(conversation.id))
          updates[conversation.id] ?? conversation,
      for (final entry in updates.entries)
        if (!currentIds.contains(entry.key) &&
            !moveToTopIds.contains(entry.key))
          entry.value,
    ];

    return [...movedToTop, ...remaining];
  }
}
