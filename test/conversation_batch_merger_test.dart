import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/contact.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/logic/conversation/conversation_state.dart';
import 'package:message_pro/logic/conversation/services/conversation_batch_merger.dart';

Conversation conversation(int id, {int updatedSeconds = 0}) {
  final updatedAt = DateTime.utc(
    2026,
    1,
    1,
  ).add(Duration(seconds: updatedSeconds));
  return Conversation(
    id: id,
    accountId: 1,
    inboxId: 1,
    contact: Contact(id: id, name: 'Contact $id'),
    createdAt: updatedAt,
    updatedAt: updatedAt,
  );
}

void main() {
  group('ConversationBatchMerger', () {
    test(
      'updates existing rows in place and appends new rows without moving',
      () {
        final current = [conversation(1), conversation(2), conversation(3)];
        final updated = conversation(2, updatedSeconds: 10);
        final added = conversation(4, updatedSeconds: 20);

        final result = ConversationBatchMerger.merge(
          current: current,
          updates: {2: updated, 4: added},
          moveToTopIds: const {},
        );

        expect(result.map((item) => item.id), [1, 2, 3, 4]);
        expect(identical(result[1], updated), isTrue);
      },
    );

    test('moves only requested rows to the top in update-time order', () {
      final current = [conversation(1), conversation(2), conversation(3)];
      final updated2 = conversation(2, updatedSeconds: 20);
      final updated3 = conversation(3, updatedSeconds: 10);
      final added4 = conversation(4, updatedSeconds: 30);

      final result = ConversationBatchMerger.merge(
        current: current,
        updates: {2: updated2, 3: updated3, 4: added4},
        moveToTopIds: const {2, 4},
      );

      expect(result.map((item) => item.id), [4, 2, 1, 3]);
      expect(identical(result.last, updated3), isTrue);
    });
  });

  test(
    'ConversationState compares unchanged list identity in constant time',
    () {
      final rows = [conversation(1), conversation(2)];
      final state = ConversationState(conversations: rows);

      expect(state.copyWith(isLoading: true), isNot(state));
      expect(ConversationState(conversations: rows), state);
      expect(ConversationState(conversations: [...rows]), isNot(state));
    },
  );
}
