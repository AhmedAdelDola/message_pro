import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/logic/conversation/conversation_state.dart';

void main() {
  Map<String, dynamic> baseConvJson({
    int id = 1,
    String status = 'open',
    int unreadCount = 0,
    dynamic waitingSince,
    Map<String, dynamic>? lastNonActivity,
    Map<String, dynamic>? lastPublic,
  }) {
    return {
      'id': id,
      'account_id': 339,
      'inbox_id': 357,
      'status': status,
      'unread_count': unreadCount,
      'waiting_since': waitingSince,
      'updated_at': 1796219392,
      'created_at': 1796219391,
      'meta': {
        'sender': {'id': 10, 'name': 'Test Customer'},
      },
      if (lastNonActivity != null) 'last_non_activity_message': lastNonActivity,
      if (lastPublic != null) 'last_public_message': lastPublic,
    };
  }

  group('Conversation.isUnreplied & fromJson', () {
    test('returns true when last public message is incoming', () {
      final conv = Conversation.fromJson(
        baseConvJson(
          lastPublic: {
            'id': 100,
            'conversation_id': 1,
            'content': 'Hello?',
            'message_type': 0,
            'private': false,
            'created_at': 1796219391,
          },
        ),
      );
      expect(conv.isUnreplied(), isTrue);
    });

    test('returns false when last public message is outgoing', () {
      final conv = Conversation.fromJson(
        baseConvJson(
          unreadCount: 1,
          lastPublic: {
            'id': 101,
            'conversation_id': 1,
            'content': 'Hi there!',
            'message_type': 1,
            'private': false,
            'created_at': 1796219392,
          },
        ),
      );
      expect(conv.isUnreplied(), isFalse);
    });

    test('returns false when last public message is a template (message_type 3)', () {
      final conv = Conversation.fromJson(
        baseConvJson(
          unreadCount: 1,
          lastPublic: {
            'id': 102,
            'conversation_id': 1,
            'content': 'Template reply',
            'message_type': 3,
            'private': false,
            'created_at': 1796219392,
          },
        ),
      );
      expect(conv.isUnreplied(), isFalse);
    });

    test('stays unreplied when agent wrote a private note after customer message', () {
      final conv = Conversation.fromJson(
        baseConvJson(
          unreadCount: 0,
          waitingSince: 1796219391,
          lastNonActivity: {
            'id': 103,
            'conversation_id': 1,
            'content': 'Internal note for team',
            'message_type': 1,
            'private': true,
            'created_at': 1796219395,
          },
          lastPublic: {
            'id': 100,
            'conversation_id': 1,
            'content': 'Customer still waiting',
            'message_type': 0,
            'private': false,
            'created_at': 1796219391,
          },
        ),
      );
      expect(conv.waitingSince, isNotNull);
      expect(conv.lastPublicMessage?.id, 100);
      expect(conv.isUnreplied(), isTrue);
    });

    test('excludes resolved conversations unless activeStatusFilter is resolved', () {
      final conv = Conversation.fromJson(
        baseConvJson(
          status: 'resolved',
          lastPublic: {
            'id': 100,
            'conversation_id': 1,
            'content': 'Thanks!',
            'message_type': 0,
            'private': false,
            'created_at': 1796219391,
          },
        ),
      );
      expect(conv.isUnreplied(activeStatusFilter: 'all'), isFalse);
      expect(conv.isUnreplied(activeStatusFilter: 'resolved'), isTrue);
    });

    test('uses waiting_since when lastMessage is absent', () {
      final conv = Conversation.fromJson(
        baseConvJson(unreadCount: 0, waitingSince: 1796219391),
      );
      expect(conv.isUnreplied(), isTrue);
    });
  });

  group('ConversationState.apiSortBy', () {
    test('maps newest and oldest to server sort_by parameters', () {
      const newestState = ConversationState(sortBy: 'newest');
      const oldestState = ConversationState(sortBy: 'oldest');
      expect(newestState.apiSortBy, 'last_activity_at_desc');
      expect(oldestState.apiSortBy, 'last_activity_at_asc');
    });
  });
}
