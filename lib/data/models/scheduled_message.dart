import 'package:equatable/equatable.dart';

/// Represents a scheduled outgoing message group returned by
/// `/api/v1/accounts/:account_id/conversations/:conversation_id/scheduled_messages`.
class ScheduledMessage extends Equatable {
  final int id;
  final int conversationId;
  final String status; // scheduled, failed, dispatched, cancelled
  final DateTime scheduledAt;
  final DateTime createdAt;
  final String content;
  final List<String> filenames;
  final String? error;
  final int? senderId;
  final String? senderName;
  final List<int> messageIds;

  const ScheduledMessage({
    required this.id,
    required this.conversationId,
    required this.status,
    required this.scheduledAt,
    required this.createdAt,
    required this.content,
    this.filenames = const [],
    this.error,
    this.senderId,
    this.senderName,
    this.messageIds = const [],
  });

  bool get isScheduled => status == 'scheduled';
  bool get isFailed => status == 'failed';
  bool get isDispatched => status == 'dispatched';
  bool get isCancelled => status == 'cancelled';
  bool get isPending => isScheduled || isFailed;
  bool get isTerminal => isDispatched || isCancelled;

  factory ScheduledMessage.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v, [int fallback = 0]) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '') ?? fallback;
    }

    DateTime parseScheduledAt(dynamic raw) {
      if (raw is String && raw.trim().isNotEmpty) {
        final parsed = DateTime.tryParse(raw.trim());
        if (parsed != null) return parsed.toLocal();
      } else if (raw is num && raw > 0) {
        final val = raw.toInt();
        return DateTime.fromMillisecondsSinceEpoch(
          val > 1e11 ? val : val * 1000,
        ).toLocal();
      }
      return DateTime.now();
    }

    DateTime parseCreatedAt(dynamic raw) {
      if (raw is num && raw > 0) {
        final val = raw.toInt();
        return DateTime.fromMillisecondsSinceEpoch(
          val > 1e11 ? val : val * 1000,
        ).toLocal();
      } else if (raw is String && raw.trim().isNotEmpty) {
        final asNum = int.tryParse(raw.trim());
        if (asNum != null && asNum > 0) {
          return DateTime.fromMillisecondsSinceEpoch(
            asNum > 1e11 ? asNum : asNum * 1000,
          ).toLocal();
        }
        final parsed = DateTime.tryParse(raw.trim());
        if (parsed != null) return parsed.toLocal();
      }
      return DateTime.now();
    }

    final rawFilenames = json['filenames'];
    final filenames = rawFilenames is List
        ? rawFilenames.map((e) => e.toString()).toList()
        : const <String>[];

    final rawMsgIds = json['message_ids'];
    final messageIds = rawMsgIds is List
        ? rawMsgIds.map((e) => parseInt(e)).where((id) => id > 0).toList()
        : const <int>[];

    final sender = json['sender'] is Map
        ? Map<String, dynamic>.from(json['sender'] as Map)
        : null;

    final rawError = json['error']?.toString().trim();

    return ScheduledMessage(
      id: parseInt(json['id']),
      conversationId: parseInt(json['conversation_id']),
      status: (json['status']?.toString().toLowerCase() ?? 'scheduled').trim(),
      scheduledAt: parseScheduledAt(json['scheduled_at']),
      createdAt: parseCreatedAt(json['created_at']),
      content: json['content']?.toString() ?? '',
      filenames: filenames,
      error: (rawError == null || rawError.isEmpty) ? null : rawError,
      senderId: sender != null ? parseInt(sender['id']) : null,
      senderName: sender?['name']?.toString(),
      messageIds: messageIds,
    );
  }

  ScheduledMessage copyWith({
    int? id,
    int? conversationId,
    String? status,
    DateTime? scheduledAt,
    DateTime? createdAt,
    String? content,
    List<String>? filenames,
    String? error,
    int? senderId,
    String? senderName,
    List<int>? messageIds,
  }) {
    return ScheduledMessage(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      status: status ?? this.status,
      scheduledAt: scheduledAt ?? this.scheduledAt,
      createdAt: createdAt ?? this.createdAt,
      content: content ?? this.content,
      filenames: filenames ?? this.filenames,
      error: error,
      senderId: senderId ?? this.senderId,
      senderName: senderName ?? this.senderName,
      messageIds: messageIds ?? this.messageIds,
    );
  }

  @override
  List<Object?> get props => [
        id,
        conversationId,
        status,
        scheduledAt,
        createdAt,
        content,
        filenames,
        error,
        senderId,
        senderName,
        messageIds,
      ];
}
