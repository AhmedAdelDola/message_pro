import 'dart:async';
import 'package:message_pro/core/network/websocket_client.dart';
import 'package:message_pro/data/models/message.dart';
import 'package:message_pro/data/models/scheduled_message.dart';

/// Handles WebSocket realtime events specifically for an active chat conversation.
/// Decouples event subscription and payload parsing from [ChatCubit].
class ChatRealtimeHandler {
  final ActionCableClient ws;
  final int conversationId;
  final int? accountId;
  StreamSubscription<RealtimeEvent>? _eventSub;
  StreamSubscription<void>? _reconnectSub;

  ChatRealtimeHandler({
    required this.ws,
    required this.conversationId,
    this.accountId,
  });

  int? _extractConversationId(Map<String, dynamic> payload, {bool allowTopLevelId = false}) {
    final candidates = [
      payload['conversation_id'],
      payload['conversation']?['display_id'],
      payload['conversation']?['id'],
      if (allowTopLevelId) payload['id'],
    ];
    for (final raw in candidates) {
      if (raw == null) continue;
      final parsed = raw is int ? raw : int.tryParse(raw.toString());
      if (parsed != null && parsed > 0) {
        return parsed;
      }
    }
    return null;
  }

  bool _matchesConversationId(Map<String, dynamic> payload, {bool allowTopLevelId = false}) {
    final candidates = [
      payload['conversation_id'],
      payload['conversation']?['display_id'],
      payload['conversation']?['id'],
      if (allowTopLevelId) payload['id'],
    ];
    bool foundAny = false;
    for (final raw in candidates) {
      if (raw == null) continue;
      final parsed = raw is int ? raw : int.tryParse(raw.toString());
      if (parsed != null && parsed > 0) {
        foundAny = true;
        if (parsed == conversationId) return true;
      }
    }
    return !foundAny;
  }

  /// Guards against events belonging to other workspaces or other conversations.
  bool isEventForThisChat(Map<String, dynamic> payload, {bool allowTopLevelId = false}) {
    if (accountId != null && accountId! > 0) {
      final eventAccIdRaw = payload['account_id'] ??
          payload['account']?['id'] ??
          payload['conversation']?['account_id'] ??
          payload['message']?['account_id'];
      if (eventAccIdRaw != null) {
        final parsedAcc = eventAccIdRaw is int ? eventAccIdRaw : int.tryParse(eventAccIdRaw.toString());
        if (parsedAcc != null && parsedAcc > 0 && parsedAcc != accountId) {
          return false;
        }
      }
    }

    return _matchesConversationId(payload, allowTopLevelId: allowTopLevelId);
  }

  void startListening({
    required void Function(Message msg, Map<String, dynamic> rawPayload) onMessageCreated,
    required void Function(Message updatedMsg) onMessageUpdated,
    required void Function() onCollaboratorsChanged,
    required void Function(DateTime seenDt) onContactLastSeenAt,
    required void Function(String userName) onTypingOn,
    required void Function(String userName) onTypingOff,
    required void Function() onReconnected,
    void Function(ScheduledMessage scheduled)? onScheduledMessageUpdated,
    void Function(String status)? onConversationStatusChanged,
  }) {
    _reconnectSub = ws.onReconnected.listen((_) => onReconnected());

    _eventSub = ws.events.listen((event) {
      final name = event.event;
      final payload = event.data;

      final isConversationLevelEvent = name == 'conversation.contact_last_seen_at' ||
          name == 'conversation.read' ||
          name == 'conversation.status_changed' ||
          name == 'conversation.updated';

      if (!isEventForThisChat(payload, allowTopLevelId: isConversationLevelEvent)) {
        return;
      }

      if (name == 'message.created') {
        final convId = _extractConversationId(payload);
        if (convId != null && _matchesConversationId(payload)) {
          final msg = Message.fromJson(payload);
          onMessageCreated(msg, payload);
        }
      } else if (name == 'message.updated' || name == 'message.reactions_updated') {
        final convId = _extractConversationId(payload);
        if (convId != null && _matchesConversationId(payload)) {
          final msgData = payload['message'] is Map ? payload['message'] : payload;
          final updatedMsg = Message.fromJson(Map<String, dynamic>.from(msgData));
          onMessageUpdated(updatedMsg);
        }
      } else if (name == 'contact.collaborators_changed') {
        onCollaboratorsChanged();
      } else if (name == 'conversation.contact_last_seen_at' || name == 'conversation.read') {
        final rawConvId = payload['id'] ?? payload['conversation_id'];
        final convId = rawConvId is int ? rawConvId : int.tryParse(rawConvId?.toString() ?? '');
        if (convId != null && convId == conversationId) {
          final lastSeen = payload['contact_last_seen_at'];
          if (lastSeen is num && lastSeen > 0) {
            final seenDt = DateTime.fromMillisecondsSinceEpoch(
              lastSeen > 1e11 ? lastSeen.toInt() : (lastSeen * 1000).toInt(),
            );
            onContactLastSeenAt(seenDt);
          }
        }
      } else if (name == 'conversation.typing_on') {
        final rawConvId = payload['conversation_id'];
        final convId = rawConvId is int ? rawConvId : int.tryParse(rawConvId?.toString() ?? '');
        if (convId != null && convId == conversationId) {
          final user = payload['user'];
          final name = user is Map ? user['name']?.toString() ?? 'User' : 'Customer';
          onTypingOn(name);
        }
      } else if (name == 'conversation.typing_off') {
        final rawConvId = payload['conversation_id'];
        final convId = rawConvId is int ? rawConvId : int.tryParse(rawConvId?.toString() ?? '');
        if (convId != null && convId == conversationId) {
          final user = payload['user'];
          final name = user is Map ? user['name']?.toString() ?? 'User' : 'Customer';
          onTypingOff(name);
        }
      } else if (name == 'conversation.status_changed' || name == 'conversation.updated') {
        final raw = payload['conversation'] is Map
            ? payload['conversation'] as Map
            : payload;
        final rawConvId = raw['id'] ?? payload['conversation_id'] ?? payload['id'];
        final convId = rawConvId is int ? rawConvId : int.tryParse(rawConvId?.toString() ?? '');
        if (convId == null || convId == conversationId) {
          final status = raw['status']?.toString().trim();
          if (status != null && status.isNotEmpty) {
            onConversationStatusChanged?.call(status);
          }
        }
      } else if (name == 'scheduled_message.updated') {
        final rawConvId = payload['conversation_id'] ?? payload['conversation']?['id'];
        final convId = rawConvId is int ? rawConvId : int.tryParse(rawConvId?.toString() ?? '');
        if (convId == null || convId == conversationId) {
          final scheduled = ScheduledMessage.fromJson(payload);
          onScheduledMessageUpdated?.call(scheduled);
        }
      }
    });
  }

  void dispose() {
    _eventSub?.cancel();
    _reconnectSub?.cancel();
  }
}
