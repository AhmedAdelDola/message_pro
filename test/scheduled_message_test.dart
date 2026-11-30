import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/data/models/scheduled_message.dart';
import 'package:message_pro/data/repositories/services/scheduled_message_service.dart';

void main() {
  group('ScheduledMessage model', () {
    test('parses scheduled record from API JSON', () {
      final json = {
        'id': 42,
        'conversation_id': 139,
        'status': 'scheduled',
        'scheduled_at': '2026-11-30T15:00:00Z',
        'created_at': 1795924800,
        'content': 'Your appointment reminder',
        'filenames': ['brochure.pdf'],
        'error': null,
        'sender': {'id': 7, 'name': 'Agent'},
        'message_ids': [],
      };

      final item = ScheduledMessage.fromJson(json);

      expect(item.id, 42);
      expect(item.conversationId, 139);
      expect(item.isScheduled, isTrue);
      expect(item.isPending, isTrue);
      expect(item.isTerminal, isFalse);
      expect(item.content, 'Your appointment reminder');
      expect(item.filenames, ['brochure.pdf']);
      expect(item.error, isNull);
      expect(item.senderId, 7);
      expect(item.senderName, 'Agent');
      expect(item.messageIds, isEmpty);
    });

    test('parses failed, dispatched and cancelled statuses', () {
      final failed = ScheduledMessage.fromJson({
        'id': 1,
        'conversation_id': 10,
        'status': 'failed',
        'scheduled_at': '2026-11-30T15:00:00Z',
        'created_at': 1795924800,
        'content': 'Hi',
        'error': '24h WhatsApp reply window closed',
      });
      expect(failed.isFailed, isTrue);
      expect(failed.isPending, isTrue);
      expect(failed.error, '24h WhatsApp reply window closed');

      final dispatched = ScheduledMessage.fromJson({
        'id': 2,
        'conversation_id': 10,
        'status': 'dispatched',
        'scheduled_at': '2026-11-30T15:00:00Z',
        'created_at': 1795924800,
        'content': 'Hi',
        'message_ids': [901, 902],
      });
      expect(dispatched.isDispatched, isTrue);
      expect(dispatched.isTerminal, isTrue);
      expect(dispatched.messageIds, [901, 902]);

      final cancelled = ScheduledMessage.fromJson({
        'id': 3,
        'conversation_id': 10,
        'status': 'cancelled',
        'scheduled_at': '2026-11-30T15:00:00Z',
        'created_at': 1795924800,
        'content': 'Hi',
      });
      expect(cancelled.isCancelled, isTrue);
      expect(cancelled.isTerminal, isTrue);
    });

    test('formats scheduled_at ISO8601 with explicit timezone offset', () {
      final dt = DateTime(2026, 11, 30, 17, 0, 0);
      final formatted = ScheduledMessageService.formatIso8601WithOffset(dt);
      expect(
        RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}[+-]\d{2}:\d{2}$')
            .hasMatch(formatted),
        isTrue,
      );
    });

    test('Conversation.fromJson parses optional scheduled_messages', () {
      final conv = Conversation.fromJson({
        'id': 139,
        'account_id': 1,
        'inbox_id': 5,
        'status': 'open',
        'meta': {
          'sender': {'id': 10, 'name': 'Ahmed'},
        },
        'scheduled_messages': [
          {
            'id': 42,
            'conversation_id': 139,
            'status': 'scheduled',
            'scheduled_at': '2026-11-30T15:00:00Z',
            'created_at': 1795924800,
            'content': 'Follow up',
            'filenames': [],
            'message_ids': [],
          }
        ],
      });

      expect(conv.scheduledMessages.length, 1);
      expect(conv.scheduledMessages.first.id, 42);
      expect(conv.scheduledMessages.first.content, 'Follow up');
    });
  });
}
