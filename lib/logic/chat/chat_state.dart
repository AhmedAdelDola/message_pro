import 'package:equatable/equatable.dart';
import '../../data/models/message.dart';
import '../../data/models/scheduled_message.dart';

class ChatState extends Equatable {
  final int conversationId;
  final List<Message> messages;
  final List<ScheduledMessage> scheduledMessages;
  final bool isLoading;
  final bool isLoadingOlder;
  final bool hasMoreMessages;
  final bool isSending;
  final bool isScheduling;
  final String? errorMessage;
  final String? scheduleError;
  final String status;
  final Set<String> typingUsers;
  final List<Map<String, String>> cannedResponses;

  const ChatState({
    required this.conversationId,
    this.messages = const [],
    this.scheduledMessages = const [],
    this.isLoading = false,
    this.isLoadingOlder = false,
    this.hasMoreMessages = true,
    this.isSending = false,
    this.isScheduling = false,
    this.errorMessage,
    this.scheduleError,
    this.status = 'open',
    this.typingUsers = const {},
    this.cannedResponses = const [],
  });

  ChatState copyWith({
    int? conversationId,
    List<Message>? messages,
    List<ScheduledMessage>? scheduledMessages,
    bool? isLoading,
    bool? isLoadingOlder,
    bool? hasMoreMessages,
    bool? isSending,
    bool? isScheduling,
    String? errorMessage,
    String? scheduleError,
    String? status,
    Set<String>? typingUsers,
    List<Map<String, String>>? cannedResponses,
  }) {
    return ChatState(
      conversationId: conversationId ?? this.conversationId,
      messages: messages ?? this.messages,
      scheduledMessages: scheduledMessages ?? this.scheduledMessages,
      isLoading: isLoading ?? this.isLoading,
      isLoadingOlder: isLoadingOlder ?? this.isLoadingOlder,
      hasMoreMessages: hasMoreMessages ?? this.hasMoreMessages,
      isSending: isSending ?? this.isSending,
      isScheduling: isScheduling ?? this.isScheduling,
      errorMessage: errorMessage,
      scheduleError: scheduleError,
      status: status ?? this.status,
      typingUsers: typingUsers ?? this.typingUsers,
      cannedResponses: cannedResponses ?? this.cannedResponses,
    );
  }

  @override
  List<Object?> get props => [
        conversationId,
        messages,
        scheduledMessages,
        isLoading,
        isLoadingOlder,
        hasMoreMessages,
        isSending,
        isScheduling,
        errorMessage,
        scheduleError,
        status,
        typingUsers,
        cannedResponses,
      ];
}
