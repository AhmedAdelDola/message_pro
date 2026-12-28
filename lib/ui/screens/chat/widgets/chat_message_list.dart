import 'package:flutter/material.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import '../../../../data/models/conversation.dart';
import '../../../../data/models/message.dart';
import '../../../../data/models/scheduled_message.dart';
import '../../../../data/models/user.dart';
import 'bubble/bubble_attachments_view.dart';
import 'message_bubble.dart';
import 'scheduled_messages_panel.dart';
import 'workflow_steps_group.dart';

abstract class ChatListItem {
  DateTime get createdAt;
}

class ChatSingleMessageItem extends ChatListItem {
  final Message message;
  final bool isAiFallback;
  ChatSingleMessageItem(this.message, {this.isAiFallback = false});

  @override
  DateTime get createdAt => message.createdAt;
}

class ChatActivityGroupItem extends ChatListItem {
  final List<Message> messages;
  ChatActivityGroupItem(this.messages);

  @override
  DateTime get createdAt => messages.first.createdAt;
}

class ChatScheduledBannerItem extends ChatListItem {
  final List<ScheduledMessage> scheduledMessages;
  final DateTime _anchorTime;

  ChatScheduledBannerItem(this.scheduledMessages)
    : _anchorTime = scheduledMessages
          .map((s) => s.createdAt)
          .reduce((a, b) => a.isAfter(b) ? a : b);

  @override
  DateTime get createdAt => _anchorTime;
}

class ChatMessageList extends StatefulWidget {
  final List<Message> messages;
  final ScrollController scrollController;
  final int? highlightedMessageId;
  final Conversation conversation;
  final User? currentUser;
  final ValueChanged<Message> onReply;
  final void Function(int messageId, [List<dynamic>? items]) onScrollToMessage;
  final GlobalKey Function(int messageId)? messageKeyForId;
  final ValueChanged<Message>? onForward;
  final ValueChanged<Message> onEditMessage;
  final ValueChanged<Message>? onDeleteMessage;
  final void Function(Message message, String emoji) onReact;
  final ValueChanged<Message> onViewReactions;
  final ValueChanged<Message> onRetry;
  final Future<void> Function() onRefresh;
  final void Function(List<ChatListItem> items)? onItemsCalculated;
  final List<ScheduledMessage> scheduledMessages;
  final Future<void> Function(ScheduledMessage item)? onRescheduleScheduled;
  final Future<void> Function(ScheduledMessage item)? onCancelScheduled;

  const ChatMessageList({
    super.key,
    required this.messages,
    required this.scrollController,
    required this.highlightedMessageId,
    required this.conversation,
    required this.currentUser,
    required this.onReply,
    this.onForward,
    required this.onScrollToMessage,
    this.messageKeyForId,
    required this.onEditMessage,
    this.onDeleteMessage,
    required this.onReact,
    required this.onViewReactions,
    required this.onRetry,
    required this.onRefresh,
    this.onItemsCalculated,
    this.scheduledMessages = const [],
    this.onRescheduleScheduled,
    this.onCancelScheduled,
  });

  @override
  State<ChatMessageList> createState() => _ChatMessageListState();

  static bool? _parseAssignmentActivity(Message msg) {
    if (!msg.isActivity) return null;
    final c = (msg.content ?? '').toLowerCase();
    if (c.contains('assigning ai agent') ||
        ((c.contains('assigned this contact to') ||
                c.contains('assigned to')) &&
            (c.contains('agent') || c.contains('bot') || c.contains('🤖')))) {
      return true;
    }
    if (c.contains('assigned') ||
        c.contains('unassigned') ||
        c.contains('self-assigned') ||
        c.contains('took over')) {
      return false;
    }
    return null;
  }

  static Set<int> _computeAiFallbackMessageIds(
    List<Message> messages,
    Conversation conversation,
  ) {
    final hasAssignmentActivity = messages.any(
      (m) => _parseAssignmentActivity(m) != null,
    );
    bool aiActive = !hasAssignmentActivity && conversation.isAiAgentHandling;
    final result = <int>{};

    for (final msg in messages) {
      if (msg.isActivity &&
          !(msg.referral != null && msg.referral!.hasContent)) {
        final assignedToAi = _parseAssignmentActivity(msg);
        if (assignedToAi != null) {
          aiActive = assignedToAi;
        }
        continue;
      }

      if (msg.isOutgoing) {
        if (msg.isBot) {
          aiActive = true;
        } else if (msg.isSentByAgent) {
          aiActive = false;
        } else if (aiActive &&
            msg.senderId == null &&
            (msg.senderType == null || msg.senderType!.trim().isEmpty)) {
          result.add(msg.id);
        }
      }
    }
    return result;
  }

  static bool _isSameSenderGroup(
    ChatSingleMessageItem a,
    ChatSingleMessageItem b,
  ) {
    final msgA = a.message;
    final msgB = b.message;
    if (msgA.createdAt.year != msgB.createdAt.year ||
        msgA.createdAt.month != msgB.createdAt.month ||
        msgA.createdAt.day != msgB.createdAt.day) {
      return false;
    }

    if (msgA.isIncoming && msgB.isIncoming) {
      if (msgA.senderId != null && msgB.senderId != null) {
        return msgA.senderId == msgB.senderId;
      }
      return true;
    }

    if (!msgA.isOutgoing || !msgB.isOutgoing) return false;

    final aBot = msgA.isBot || a.isAiFallback;
    final bBot = msgB.isBot || b.isAiFallback;
    if (aBot != bBot) return false;
    if (aBot && bBot) return true;

    if (msgA.isSentByAgent != msgB.isSentByAgent) return false;
    if (msgA.senderId != null || msgB.senderId != null) {
      return msgA.senderId == msgB.senderId;
    }

    final nameA = (msgA.senderName ?? '').trim().toLowerCase();
    final nameB = (msgB.senderName ?? '').trim().toLowerCase();
    return nameA == nameB;
  }

  static bool _isGroupableImageOnlyMessage(
    Message msg, [
    Set<int> repliedToIds = const {},
  ]) {
    if (msg.isActivity ||
        msg.isDeleted ||
        msg.status == 'failed' ||
        msg.isTemplate ||
        msg.referral != null ||
        msg.inReplyToId != null ||
        repliedToIds.contains(msg.id)) {
      return false;
    }
    if ((msg.content ?? '').trim().isNotEmpty) return false;
    return msg.attachments.isNotEmpty &&
        msg.attachments.every(BubbleAttachmentsView.isImageAttachment);
  }
}

class _ChatMessageListState extends State<ChatMessageList> {
  List<Message>? _cachedMessages;
  List<ScheduledMessage>? _cachedScheduledMessages;
  bool? _cachedConversationAiState;
  List<ChatListItem> _cachedListItems = const [];
  Map<int, Message> _cachedMessageById = const {};
  List<ChatListItem> _cachedReversedItems = const [];

  void _refreshDerivedData() {
    final messages = widget.messages;
    final scheduledMessages = widget.scheduledMessages;
    final aiHandling = widget.conversation.isAiAgentHandling;
    if (identical(_cachedMessages, messages) &&
        identical(_cachedScheduledMessages, scheduledMessages) &&
        _cachedConversationAiState == aiHandling) {
      return;
    }

    _cachedMessages = messages;
    _cachedScheduledMessages = scheduledMessages;
    _cachedConversationAiState = aiHandling;
    final aiFallbackIds = ChatMessageList._computeAiFallbackMessageIds(
      messages,
      widget.conversation,
    );
    final repliedToIds = messages
        .map((message) => message.inReplyToId)
        .whereType<int>()
        .toSet();
    final listItems = <ChatListItem>[];
    int idx = 0;
    while (idx < messages.length) {
      final msg = messages[idx];
      if (msg.isActivity &&
          !(msg.referral != null && msg.referral!.hasContent)) {
        final group = <Message>[msg];
        int j = idx + 1;
        while (j < messages.length && rawActivityMatches(messages[j], msg)) {
          group.add(messages[j]);
          j++;
        }
        if (group.length >= 2) {
          listItems.add(ChatActivityGroupItem(group));
          idx = j;
          continue;
        }
      }

      final firstItem = ChatSingleMessageItem(
        msg,
        isAiFallback: aiFallbackIds.contains(msg.id),
      );
      if (ChatMessageList._isGroupableImageOnlyMessage(msg, repliedToIds)) {
        final albumMsgs = <Message>[msg];
        final combinedAttachments = List<MessageAttachment>.from(
          msg.attachments,
        );
        int j = idx + 1;
        while (j < messages.length) {
          final nextMsg = messages[j];
          if (!ChatMessageList._isGroupableImageOnlyMessage(
            nextMsg,
            repliedToIds,
          )) {
            break;
          }
          if (nextMsg.private != msg.private) break;
          if (combinedAttachments.length + nextMsg.attachments.length > 10) {
            break;
          }
          if (nextMsg.createdAt.difference(albumMsgs.last.createdAt).abs() >
              const Duration(minutes: 2)) {
            break;
          }
          final nextItem = ChatSingleMessageItem(
            nextMsg,
            isAiFallback: aiFallbackIds.contains(nextMsg.id),
          );
          if (!ChatMessageList._isSameSenderGroup(firstItem, nextItem)) break;
          albumMsgs.add(nextMsg);
          combinedAttachments.addAll(nextMsg.attachments);
          j++;
        }
        if (albumMsgs.length >= 2) {
          listItems.add(
            ChatSingleMessageItem(
              albumMsgs.first.copyWith(
                attachments: combinedAttachments,
                status: albumMsgs.last.status,
                createdAt: albumMsgs.last.createdAt,
              ),
              isAiFallback: firstItem.isAiFallback,
            ),
          );
          idx = j;
          continue;
        }
      }
      listItems.add(firstItem);
      idx++;
    }

    if (scheduledMessages.isNotEmpty) {
      final bannerItem = ChatScheduledBannerItem(scheduledMessages);
      final insertIdx = listItems.indexWhere(
        (item) => item.createdAt.isAfter(bannerItem.createdAt),
      );
      if (insertIdx == -1) {
        listItems.add(bannerItem);
      } else {
        listItems.insert(insertIdx, bannerItem);
      }
    }

    _cachedListItems = listItems;
    _cachedReversedItems = listItems.reversed.toList(growable: false);
    _cachedMessageById = {for (final message in messages) message.id: message};
    widget.onItemsCalculated?.call(listItems);
  }

  @override
  Widget build(BuildContext context) {
    _refreshDerivedData();
    final listItems = _cachedListItems;
    final messageById = _cachedMessageById;
    final reversedItems = _cachedReversedItems;

    return RefreshIndicator(
      onRefresh: widget.onRefresh,
      child: ListView.builder(
        key: PageStorageKey('chat_msgs_${widget.conversation.id}'),
        controller: widget.scrollController,
        reverse: true,
        padding: EdgeInsets.symmetric(vertical: 12.h),
        itemCount: reversedItems.length,
        itemBuilder: (context, index) {
          final item = reversedItems[index];
          final nextItem = index < reversedItems.length - 1
              ? reversedItems[index + 1]
              : null;
          // In reverse list, the chronologically previous item is nextItem (higher index = older)
          final showDateHeader =
              nextItem == null ||
              nextItem.createdAt.day != item.createdAt.day ||
              nextItem.createdAt.month != item.createdAt.month;

          if (item is ChatScheduledBannerItem) {
            return ScheduledMessagesPanel(
              key: ValueKey(
                'scheduled_banner_${item.scheduledMessages.length}_${item.scheduledMessages.first.id}',
              ),
              scheduledMessages: item.scheduledMessages,
              onReschedule: widget.onRescheduleScheduled ?? (_) async {},
              onCancel: widget.onCancelScheduled ?? (_) async {},
            );
          } else if (item is ChatActivityGroupItem) {
            return WorkflowStepsGroupWidget(
              key: ValueKey(
                'activity_group_${item.messages.first.id}_${item.messages.length}',
              ),
              messages: item.messages,
              showDateHeader: showDateHeader,
            );
          } else if (item is ChatSingleMessageItem) {
            final msg = item.message;
            final prevChronoItem = nextItem;
            final nextChronoItem = index > 0 ? reversedItems[index - 1] : null;
            final isGroupedWithPrev =
                prevChronoItem is ChatSingleMessageItem &&
                ChatMessageList._isSameSenderGroup(prevChronoItem, item);
            final isGroupedWithNext =
                nextChronoItem is ChatSingleMessageItem &&
                ChatMessageList._isSameSenderGroup(item, nextChronoItem);

            final quotedMsg = msg.inReplyToId != null
                ? messageById[msg.inReplyToId]
                : null;
            return MessageBubble(
              key:
                  widget.messageKeyForId?.call(msg.id) ??
                  ValueKey('msg_${msg.id}'),
              message: msg,
              isHighlighted: msg.id == widget.highlightedMessageId,
              isAiFallback: item.isAiFallback,
              showSenderBadge: !isGroupedWithNext,
              isGroupedWithPrev: isGroupedWithPrev,
              isGroupedWithNext: isGroupedWithNext,
              channel: widget.conversation.channelType,
              currentUser: widget.currentUser,
              contactName: msg.senderName ?? widget.conversation.contact.name,
              contactThumbnail:
                  msg.senderAvatar ?? widget.conversation.contact.avatarUrl,
              showDateHeader: showDateHeader,
              onRetry: () => widget.onRetry(msg),
              repliedMessage: quotedMsg,
              onReply: widget.onReply,
              onForward: widget.onForward,
              onScrollToMessage: (id) =>
                  widget.onScrollToMessage(id, listItems),
              onEditMessage: widget.onEditMessage,
              onDeleteMessage: widget.onDeleteMessage,
              onReact: widget.onReact,
              onViewReactions: widget.onViewReactions,
            );
          }
          return const SizedBox.shrink();
        },
      ),
    );
  }

  static bool rawActivityMatches(Message current, Message first) {
    return current.isActivity &&
        current.createdAt.day == first.createdAt.day &&
        current.createdAt.month == first.createdAt.month;
  }
}
