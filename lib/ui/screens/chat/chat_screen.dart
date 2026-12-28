import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_screenutil/flutter_screenutil.dart';
import 'package:dio/dio.dart' show DioException, DioExceptionType;
import '../../../core/constants/app_colors.dart';
import '../../../core/di/injection_container.dart';
import '../../../core/storage/secure_storage_service.dart';
import '../../../core/services/app_diagnostics_service.dart';
import '../../../data/models/conversation.dart';
import '../../../data/models/contact.dart';
import '../../../data/models/message.dart';
import '../../../data/models/sim_call.dart';
import '../../../data/models/user.dart';
import '../../../data/repositories/conversation_repository.dart';
import '../../../data/repositories/sim_calls_repository.dart';
import '../../../logic/auth/auth_cubit.dart';
import '../../../logic/auth/auth_state.dart';
import '../../../logic/calls/advanced_dialer.dart';
import '../../../logic/chat/chat_cubit.dart';
import '../../../logic/chat/chat_state.dart';
import '../../../logic/conversation/conversation_cubit.dart';
import '../contacts/contact_details_screen.dart';
import '../settings/calls_settings_screen.dart';
import '../../../data/models/message_forward.dart';
import '../../../data/repositories/message_forward_repository.dart';
import '../../../logic/chat/message_forward_cubit.dart';
import 'widgets/forward_message_sheet.dart';
import 'widgets/chat_composer.dart';
import 'widgets/composer/schedule_message_sheet.dart';
import 'widgets/canned_responses_sheet.dart';
import 'widgets/assignee_sheet.dart';
import 'widgets/collaborators_sheet.dart';
import 'widgets/send_template_modal.dart';
import 'widgets/chat_app_bar.dart';
import 'widgets/chat_message_list.dart';
import 'widgets/chat_muted_banner.dart';
import 'widgets/chat_typing_banner.dart';
import 'widgets/chat_ai_takeover_area.dart';
import 'widgets/dialogs/snooze_options_sheet.dart';
import 'widgets/dialogs/edit_message_dialog.dart';
import 'widgets/dialogs/message_reactions_sheet.dart';
import 'widgets/dialogs/workflow_shortcuts_sheet.dart';

class ChatScreen extends StatelessWidget {
  final Conversation conversation;
  final int? initialMessageId;

  const ChatScreen({
    super.key,
    required this.conversation,
    this.initialMessageId,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider<ChatCubit>(
      create: (_) => sl<ChatCubit>(
        param1: conversation,
        param2: conversation.contactLastSeenAt,
      ),
      child: _ChatScreenContent(
        conversation: conversation,
        initialMessageId: initialMessageId,
      ),
    );
  }
}

class _ChatScreenContent extends StatefulWidget {
  final Conversation conversation;
  final int? initialMessageId;

  const _ChatScreenContent({
    required this.conversation,
    this.initialMessageId,
  });

  @override
  State<_ChatScreenContent> createState() => _ChatScreenContentState();
}

class _ChatScreenContentState extends State<_ChatScreenContent>
    with WidgetsBindingObserver {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _messageKeys = {};
  final GlobalKey<ChatComposerState> _composerKey = GlobalKey<ChatComposerState>();
  late String _status;
  late bool _isMuted;
  User? _currentAssignee;
  bool _isTakenOver = false;
  bool _isTakingOver = false;
  int? _lastMessageId;
  int _lastMessageCount = 0;
  bool _initialScrolled = false;
  bool _showScrollToBottom = false;
  int _unreadNewMessagesCount = 0;
  int _autoPrefetchPages = 0;
  late Contact _contact;
  Message? _replyingToMessage;
  int? _highlightedMessageId;
  Timer? _highlightTimer;
  bool _hasAttemptedTargetFetch = false;
  bool _hasInitialMessageScrolled = false;
  List<ChatListItem> _lastListItems = [];
  List<Message>? _aiDerivationMessages;
  Conversation? _aiDerivationConversation;
  User? _aiDerivationAssignee;
  int? _aiDerivationCurrentUserId;
  String? _aiDerivationStatus;
  bool? _aiDerivationTakenOver;
  bool? _cachedIsAiHandling;
  String? _cachedAiAgentName;

  static final RegExp _agentNameInParentheses = RegExp(
    r'\(([^)]*(?:agent|bot|🤖)[^)]*)\)',
    caseSensitive: false,
  );
  static final RegExp _agentNameAfterTo = RegExp(
    r'to (.*? agent)',
    caseSensitive: false,
  );

  int? _legacyQrInboxId;

  // Filter metadata can omit the provider for older API-backed QR inboxes.
  Future<void> _resolveLegacyQrInbox() async {
    final conversation = widget.conversation;
    final type = conversation.rawChannelType ?? conversation.channelType;
    if (type != 'Channel::Api') return;
    final result = await sl<IConversationRepository>().fetchInboxes();
    if (!mounted || conversation.inboxId != widget.conversation.inboxId) return;
    final match = result.getOrElse(() => const <Inbox>[]).any(
      (inbox) => inbox.id == conversation.inboxId && inbox.isWhatsAppQr,
    );
    if (match) setState(() => _legacyQrInboxId = conversation.inboxId);
  }

  Future<void> _forwardMessage(Message message) async {
    final auth = context.read<AuthCubit>();
    final user = auth.currentUser;
    final conversation = widget.conversation;
    if (!message.canForward || user == null ||
        (conversation.accountId > 0 && user.accountId != conversation.accountId)) {
      return;
    }
    final source = (
      accountId: user.accountId,
      conversationId: conversation.displayId ?? conversation.id,
      messageId: message.id,
      inboxId: conversation.inboxId,
    );
    final ar = Localizations.localeOf(context).languageCode == 'ar';
    FocusScope.of(context).unfocus();
    final repository = sl<MessageForwardRepository>();
    final target = await showModalBottomSheet<ForwardTarget>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      enableDrag: false,
      isDismissible: false,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) => BlocListener<AuthCubit, AuthState>(
        bloc: auth,
        listener: (ctx, _) {
          if (auth.currentUser?.accountId != source.accountId ||
              auth.currentUser?.id != user.id) {
            repository.cancel();
            if (ModalRoute.of(ctx)?.isCurrent == true) Navigator.pop(ctx);
          }
        },
        child: BlocProvider(
          create: (_) => MessageForwardCubit(repository, source)..load(),
          child: ForwardMessageSheet(message: message),
        ),
      ),
    );
    if (!mounted || target == null || auth.currentUser?.accountId != source.accountId ||
        auth.currentUser?.id != user.id) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(ar ? 'تم تحويل الرسالة إلى ${target.label}' : 'Forwarded to ${target.label}'),
    ));
  }

  void _onReplyToMessage(Message msg) {
    setState(() => _replyingToMessage = msg);
    _composerKey.currentState?.focusInput();
  }

  GlobalKey _messageKeyForId(int messageId) =>
      _messageKeys.putIfAbsent(messageId, () => GlobalKey());

  Future<void> _scrollToMessageById(
    int messageId, [
    List<dynamic>? items,
  ]) async {
    final chatCubit = context.read<ChatCubit>();
    if (!await chatCubit.loadMessagesUntil(messageId) || !mounted) return;

    await WidgetsBinding.instance.endOfFrame;
    if (!_scrollController.hasClients || !mounted) return;

    final targetKey = _messageKeyForId(messageId);
    var targetContext = targetKey.currentContext;
    if (targetContext == null) {
      final listItems = _lastListItems.isNotEmpty
          ? _lastListItems
          : (items ?? const <dynamic>[]).whereType<ChatListItem>().toList();
      final reversed = listItems.reversed.toList();
      final targetIndex = reversed.indexWhere(
        (item) => item is ChatSingleMessageItem && item.message.id == messageId,
      );
      if (targetIndex < 0 || reversed.isEmpty) return;

      final position = _scrollController.position;
      final targetOffset =
          (targetIndex / reversed.length) * position.maxScrollExtent;
      await _scrollController.animateTo(
        targetOffset.clamp(0.0, position.maxScrollExtent),
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
      );
      await WidgetsBinding.instance.endOfFrame;
    }

    if (!mounted) return;
    targetContext = targetKey.currentContext;
    if (targetContext != null && targetContext.mounted) {
      await Scrollable.ensureVisible(
        targetContext,
        duration: const Duration(milliseconds: 300),
        curve: Curves.easeOut,
        alignment: 0.5,
      );
    }

    if (!mounted) return;
    setState(() => _highlightedMessageId = messageId);
    _highlightTimer?.cancel();
    _highlightTimer = Timer(const Duration(milliseconds: 2500), () {
      if (mounted) setState(() => _highlightedMessageId = null);
    });
  }

  @override
  void initState() {
    super.initState();
    AppDiagnosticsService.log('chat.screen.opened');
    WidgetsBinding.instance.addObserver(this);
    _status = widget.conversation.status;
    _isMuted = widget.conversation.muted;
    _currentAssignee = widget.conversation.assignee;
    _contact = widget.conversation.contact;
    _checkWorkAccess();
    _resolveLegacyQrInbox();
    _highlightedMessageId = widget.initialMessageId;
    _scrollController.addListener(_onScroll);

    if (widget.initialMessageId != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _checkAndLoadTargetMessage();
      });
    }
  }

  void _checkAndLoadTargetMessage() {
    if (widget.initialMessageId == null || _hasAttemptedTargetFetch) return;
    _hasAttemptedTargetFetch = true;
    final cubit = context.read<ChatCubit>();
    if (!cubit.state.messages.any((m) => m.id == widget.initialMessageId)) {
      cubit.loadTargetMessage(widget.initialMessageId!);
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final pixels = _scrollController.position.pixels;

    // Reset unread badge and hide button once user returns to the bottom
    if (pixels <= 80 && (_showScrollToBottom || _unreadNewMessagesCount > 0)) {
      setState(() {
        _showScrollToBottom = false;
        _unreadNewMessagesCount = 0;
      });
    } else if (pixels > 200 && !_showScrollToBottom) {
      setState(() => _showScrollToBottom = true);
    }

    // In reverse: true ListView, maxScrollExtent is the top of the chat (oldest messages)
    if (pixels >= _scrollController.position.maxScrollExtent - 200) {
      final chatState = context.read<ChatCubit>().state;
      if (!chatState.isLoadingOlder && chatState.hasMoreMessages) {
        context.read<ChatCubit>().loadPreviousMessages();
      }
    }
  }

  void _maybeLoadOlderIfNotScrollable(ChatState state) {
    if (state.isLoading ||
        state.isLoadingOlder ||
        !state.hasMoreMessages ||
        state.messages.isEmpty ||
        _autoPrefetchPages >= 5) {
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (pos.maxScrollExtent <= 200) {
        final current = context.read<ChatCubit>().state;
        if (!current.isLoadingOlder &&
            current.hasMoreMessages &&
            _autoPrefetchPages < 5) {
          _autoPrefetchPages++;
          context.read<ChatCubit>().loadPreviousMessages();
        }
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<ChatCubit>().reconcileScheduledMessages();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _highlightTimer?.cancel();
    _messageKeys.clear();
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool immediate = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        // In reverse: true ListView, 0.0 is the bottom (latest messages)
        if (immediate) {
          _scrollController.jumpTo(0.0);
        } else {
          _scrollController.animateTo(
            0.0,
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeOut,
          );
        }
      }
    });
  }

  Widget _buildScrollToBottomButton(bool isDark) {
    final badgeText =
        _unreadNewMessagesCount > 99 ? '99+' : '$_unreadNewMessagesCount';
    return GestureDetector(
      onTap: () {
        setState(() {
          _unreadNewMessagesCount = 0;
          _showScrollToBottom = false;
        });
        _scrollToBottom();
      },
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.topCenter,
        children: [
          Container(
            width: 42.r,
            height: 42.r,
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF1F2937) : Colors.white,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.18),
                  blurRadius: 8,
                  offset: const Offset(0, 3),
                ),
              ],
              border: Border.all(
                color: isDark ? Colors.white12 : Colors.black12,
                width: 0.8,
              ),
            ),
            child: Icon(
              Icons.keyboard_arrow_down_rounded,
              size: 24.r,
              color: isDark ? Colors.white70 : Colors.black87,
            ),
          ),
          if (_unreadNewMessagesCount > 0)
            Positioned(
              top: -8.h,
              child: Container(
                padding: EdgeInsets.symmetric(horizontal: 6.w, vertical: 2.h),
                constraints: BoxConstraints(minWidth: 20.r, minHeight: 20.r),
                decoration: BoxDecoration(
                  color: AppColors.primary,
                  borderRadius: BorderRadius.circular(10.r),
                  boxShadow: [
                    BoxShadow(
                      color: AppColors.primary.withValues(alpha: 0.35),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                alignment: Alignment.center,
                child: Text(
                  badgeText,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 11.sp,
                    fontWeight: FontWeight.bold,
                    height: 1.1,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _isAiAgentHandling(Conversation conv, List<Message> messages) {
    final currentUser = context.read<AuthCubit>().currentUser;
    final currentUserId = currentUser?.id;
    final isCached =
        identical(_aiDerivationMessages, messages) &&
        identical(_aiDerivationConversation, conv) &&
        identical(_aiDerivationAssignee, _currentAssignee) &&
        _aiDerivationCurrentUserId == currentUserId &&
        _aiDerivationStatus == _status &&
        _aiDerivationTakenOver == _isTakenOver;
    if (isCached && _cachedIsAiHandling != null) {
      return _cachedIsAiHandling!;
    }

    _aiDerivationMessages = messages;
    _aiDerivationConversation = conv;
    _aiDerivationAssignee = _currentAssignee;
    _aiDerivationCurrentUserId = currentUserId;
    _aiDerivationStatus = _status;
    _aiDerivationTakenOver = _isTakenOver;
    _cachedAiAgentName = null;

    if (_isTakenOver) return _cachedIsAiHandling = false;
    if (_currentAssignee != null &&
        currentUserId != null &&
        _currentAssignee?.id == currentUserId) {
      return _cachedIsAiHandling = false;
    }
    if (_status.toLowerCase() == 'bot') return _cachedIsAiHandling = true;

    if (_currentAssignee != null) {
      if (_currentAssignee!.isBot) return _cachedIsAiHandling = true;
      final nameLower = _currentAssignee!.name.trim().toLowerCase();
      if (nameLower == 'sales agent' ||
          nameLower == 'ai agent' ||
          nameLower == 'bot' ||
          nameLower.startsWith('🤖') ||
          nameLower.startsWith('🤠 sales agent')) {
        return _cachedIsAiHandling = true;
      }
    }

    if (conv.isAiAgentHandling) return _cachedIsAiHandling = true;
    for (int i = messages.length - 1; i >= 0; i--) {
      final msg = messages[i];
      final c = (msg.content ?? '').toLowerCase();
      if (c.contains('assigned this contact to') ||
          c.contains('assigned to')) {
        if (c.contains('agent') || c.contains('bot') || c.contains('🤖')) {
          return _cachedIsAiHandling = true;
        }
        break;
      }
    }
    return _cachedIsAiHandling = false;
  }

  String _getAiAgentName(Conversation conv, List<Message> messages) {
    if (_cachedAiAgentName != null &&
        identical(_aiDerivationMessages, messages) &&
        identical(_aiDerivationConversation, conv) &&
        identical(_aiDerivationAssignee, _currentAssignee)) {
      return _cachedAiAgentName!;
    }
    if (_currentAssignee != null && _currentAssignee!.name.isNotEmpty) {
      return _cachedAiAgentName = _currentAssignee!.name;
    }
    for (int i = messages.length - 1; i >= 0; i--) {
      final c = messages[i].content ?? '';
      final match = _agentNameInParentheses.firstMatch(c);
      if (match != null) {
        return _cachedAiAgentName = match.group(1) ?? 'Sales agent';
      }
      final match2 = _agentNameAfterTo.firstMatch(c);
      if (match2 != null) {
        return _cachedAiAgentName = match2.group(1) ?? 'Sales agent';
      }
    }
    return _cachedAiAgentName = 'Sales agent';
  }

  Future<void> _handleTakeover() async {
    final currentUser = context.read<AuthCubit>().currentUser;
    final currentUserId = currentUser?.id;
    if (currentUserId == null) return;

    final chatCubit = context.read<ChatCubit>();
    final convCubit = context.read<ConversationCubit>();

    setState(() {
      _isTakingOver = true;
    });

    try {
      final success = await chatCubit.assignAgent(currentUserId, assigneeType: 'User');
      if (!success) {
        if (mounted) {
          setState(() {
            _isTakingOver = false;
          });
          final isArabic = Localizations.localeOf(context).languageCode == 'ar';
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                isArabic ? 'تعذر تعيين المحادثة لك، حاول مرة أخرى' : 'Failed to assign conversation to you',
              ),
              behavior: SnackBarBehavior.floating,
              backgroundColor: Colors.redAccent,
            ),
          );
        }
        return;
      }
      if (_status.toLowerCase() == 'bot') {
        await chatCubit.toggleStatus('open');
        _status = 'open';
      }
      if (mounted) {
        setState(() {
          _isTakingOver = false;
          _isTakenOver = true;
          _currentAssignee = currentUser;
        });
        convCubit.loadConversations();
        final isArabic = Localizations.localeOf(context).languageCode == 'ar';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              isArabic
                  ? 'تم استلام المحادثة وتعيينها لك بنجاح، وتوقف الذكاء الاصطناعي عن الرد.'
                  : 'Conversation assigned to you. AI Agent stopped.',
            ),
            behavior: SnackBarBehavior.floating,
            backgroundColor: const Color(0xFF5850EC),
          ),
        );
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isTakingOver = false;
        });
      }
    }
  }

  void _toggleResolveReopen() async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final targetStatus = _status == 'resolved' ? 'open' : 'resolved';
    final success = await context.read<ChatCubit>().toggleStatus(targetStatus);
    if (!mounted) return;
    if (success) {
      context.read<ConversationCubit>().loadConversations();
      setState(() => _status = targetStatus);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            targetStatus == 'resolved'
                ? (isArabic ? 'تم حل وإغلاق المحادثة' : 'Conversation marked as resolved')
                : (isArabic ? 'تمت إعادة فتح المحادثة' : 'Conversation reopened'),
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(isArabic ? 'تعذر تحديث حالة المحادثة' : 'Failed to update conversation status'),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red,
        ),
      );
    }
  }

  void _showSnoozeOptions() {
    SnoozeOptionsSheet.show(
      context: context,
      status: _status,
      onSnoozeSelected: (snoozedUntil) async {
        final chatCubit = context.read<ChatCubit>();
        final convCubit = context.read<ConversationCubit>();
        final newStatus = snoozedUntil == 'unsnooze' ? 'open' : 'snoozed';
        final success = await chatCubit.toggleStatus(
          newStatus,
          snoozedUntil: snoozedUntil == 'unsnooze' ? null : snoozedUntil,
        );
        if (mounted && success) {
          convCubit.loadConversations();
          setState(() => _status = newStatus);
        }
      },
    );
  }

  Future<void> _toggleMute() async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final chatCubit = context.read<ChatCubit>();
    if (_isMuted) {
      await chatCubit.unmuteConversation();
      setState(() => _isMuted = false);
      if (mounted) {
        context.read<ConversationCubit>().loadConversations();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isArabic ? 'تم إلغاء كتم المحادثة' : 'Conversation unmuted'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    } else {
      await chatCubit.muteConversation();
      setState(() => _isMuted = true);
      if (mounted) {
        context.read<ConversationCubit>().loadConversations();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isArabic ? 'تم كتم إشعارات المحادثة' : 'Conversation muted'),
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
          ),
        );
      }
    }
  }

  Future<void> _copyConversationLink() async {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final storage = SecureStorageService();
    final baseUrl = await storage.getBaseUrl();
    final cleanBase = baseUrl.endsWith('/') ? baseUrl.substring(0, baseUrl.length - 1) : baseUrl;
    final link = '$cleanBase/app/accounts/${widget.conversation.accountId}/conversations/${widget.conversation.id}';
    await Clipboard.setData(ClipboardData(text: link));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_outline, color: Colors.white, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isArabic ? 'تم نسخ رابط المحادثة إلى الحافظة' : 'Conversation link copied to clipboard',
                ),
              ),
            ],
          ),
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 2),
        ),
      );
    }
  }

  void _showEditMessageDialog(BuildContext context, Message message) {
    EditMessageDialog.show(
      context: context,
      message: message,
      onSave: (messageId, newText) {
        return context.read<ChatCubit>().editMessage(messageId, newText);
      },
    );
  }

  void _confirmAndDeleteMessage(BuildContext context, Message message) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          isArabic ? 'حذف الرسالة' : 'Delete Message',
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        content: Text(
          isArabic
              ? 'هل أنت متأكد من حذف هذه الرسالة لدى الجميع؟ لن يمكن التراجع عن هذا الإجراء.'
              : 'Are you sure you want to delete this message for everyone? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(isArabic ? 'إلغاء' : 'Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: const Color(0xFFEF4444),
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final scaffoldMessenger = ScaffoldMessenger.of(context);
              Navigator.pop(ctx);
              final chatCubit = context.read<ChatCubit>();
              final error = await chatCubit.deleteMessage(message.id, everyone: true);
              if (mounted && error != null) {
                scaffoldMessenger.showSnackBar(
                  SnackBar(
                    content: Text(error),
                    backgroundColor: const Color(0xFFEF4444),
                    behavior: SnackBarBehavior.floating,
                  ),
                );
              }
            },
            child: Text(isArabic ? 'حذف لدى الجميع' : 'Delete for everyone'),
          ),
        ],
      ),
    );
  }

  Future<void> _onReactToMessage(Message message, String emoji) async {
    final chatCubit = context.read<ChatCubit>();
    final error = await chatCubit.sendReaction(message.id, emoji);
    if (mounted && error != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(error),
          backgroundColor: const Color(0xFFEF4444),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
  }

  void _showReactionsBottomSheet(BuildContext context, Message message) {
    MessageReactionsSheet.show(
      context: context,
      message: message,
    );
  }

  void _showAssigneeSheet() {
    final convCubit = context.read<ConversationCubit>();
    final chatCubit = context.read<ChatCubit>();
    var agents = List<User>.from(convCubit.state.agents);

    final activeAssignee = _currentAssignee;
    final isStatusBot = _status.toLowerCase() == 'bot' || (activeAssignee?.isBot ?? false);
    bool hasFetchedFresh = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            // Refresh the inbox-specific list so cached users cannot hide new assignees.
            if (!hasFetchedFresh) {
              hasFetchedFresh = true;
              convCubit.repo
                  .fetchAssignableAgents(
                    inboxId: widget.conversation.inboxId,
                    forceRefresh: true,
                  )
                  .then((freshRes) {
                freshRes.fold((_) {
                  if (sheetContext.mounted) {
                    final isArabic = Localizations.localeOf(sheetContext).languageCode == 'ar';
                    ScaffoldMessenger.of(sheetContext).showSnackBar(
                      SnackBar(
                        content: Text(
                          isArabic
                              ? 'تعذر تحديث قائمة المسؤولين'
                              : 'Could not refresh the assignee list',
                        ),
                        behavior: SnackBarBehavior.floating,
                      ),
                    );
                  }
                }, (freshList) {
                  if (sheetContext.mounted) {
                    setSheetState(() {
                      agents = freshList;
                    });
                  }
                });
              });
            }

            return AssigneeSheet(
              agents: agents,
              teams: convCubit.state.teams,
              currentAssignee: activeAssignee,
              isStatusBot: isStatusBot,
              onSelect: (agentId, {bool isAi = false, String? assigneeType}) async {
                if (isAi) {
                  final success = await chatCubit.assignAgent(agentId, assigneeType: 'AgentBot');
                  if (!success) {
                    if (mounted) {
                      final isArabic = Localizations.localeOf(context).languageCode == 'ar';
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic ? 'تعذر تعيين الوكيل الذكي' : 'Failed to assign AI agent',
                          ),
                          behavior: SnackBarBehavior.floating,
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                    }
                    return;
                  }
                  convCubit.loadConversations();

                  if (mounted) {
                    final selectedBot = agents.where((a) => a.isBot && a.id == agentId).firstOrNull;
                    setState(() {
                      _isTakenOver = false;
                      _status = 'bot';
                      _currentAssignee = selectedBot ??
                          User(
                            id: agentId ?? -1,
                            name: 'AI Agent',
                            email: '',
                            accountId: widget.conversation.accountId,
                            assigneeType: 'AgentBot',
                            type: 'ai_agent',
                            emoji: '🤖',
                          );
                    });
                  }
                } else {
                  // Human agent or Unassigned
                  final success = await chatCubit.assignAgent(agentId, assigneeType: agentId != null ? 'User' : null);
                  if (!success) {
                    if (mounted) {
                      final isArabic = Localizations.localeOf(context).languageCode == 'ar';
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            isArabic ? 'تعذر تعيين المسؤول، حاول مرة أخرى' : 'Failed to assign agent',
                          ),
                          behavior: SnackBarBehavior.floating,
                          backgroundColor: Colors.redAccent,
                        ),
                      );
                    }
                    return;
                  }

                  convCubit.loadConversations();

                  if (mounted) {
                    setState(() {
                      _isTakenOver = true;
                      if (agentId == null) {
                        _currentAssignee = null;
                      } else {
                        _currentAssignee = agents.where((a) => !a.isBot && a.id == agentId).firstOrNull ??
                            User(id: agentId, name: 'Agent', email: '', accountId: 0, assigneeType: 'User');
                      }
                    });
                  }
                }
              },
            );
          },
        );
      },
    );
  }

  void _showWorkflowShortcutsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return WorkflowShortcutsSheet(
          conversationId: widget.conversation.id,
          repository: sl<IConversationRepository>(),
        );
      },
    );
  }

  void _showCollaboratorsSheet() {
    final convCubit = context.read<ConversationCubit>();
    var agents = List<User>.from(convCubit.state.agents);
    bool hasFetchedFresh = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            if (!hasFetchedFresh) {
              hasFetchedFresh = true;
              Future.wait([
                convCubit.repo.fetchAgents(),
                convCubit.repo.fetchAssignableAgents(),
              ]).then((results) {
                final merged = <int, User>{
                  for (final a in agents) a.id: a,
                };
                for (final res in results) {
                  res.fold((_) {}, (list) {
                    for (final u in list) {
                      merged[u.id] = u;
                    }
                  });
                }
                if (merged.isNotEmpty && sheetContext.mounted) {
                  setSheetState(() {
                    agents = merged.values.toList();
                  });
                }
              });
            }

            return CollaboratorsSheet(
              conversationId: widget.conversation.id,
              workspaceAgents: agents,
              assignee: _currentAssignee ?? widget.conversation.assignee,
              chatCubit: context.read<ChatCubit>(),
              onCollaboratorsChanged: () {
                convCubit.loadConversations();
              },
            );
          },
        );
      },
    );
  }

  void _showCannedResponses() {
    final canned = context.read<ChatCubit>().state.cannedResponses;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16.r)),
      ),
      builder: (ctx) {
        return CannedResponsesSheet(
          responses: canned,
          onSelect: (content) {
            _composerKey.currentState?.insertText(content);
          },
          onSelectResponse: (content, fileUrls) {
            _composerKey.currentState?.insertSnippet(text: content, fileUrls: fileUrls);
          },
        );
      },
    );
  }

  Future<void> _showTemplatesDialog() async {
    final chatCubit = context.read<ChatCubit>();
    final templates = await chatCubit.fetchTemplates(widget.conversation.inboxId);
    if (!mounted) return;

    SendTemplateModal.show(
      context: context,
      templates: templates,
      onSend: (template) {
        chatCubit.sendTemplate(
          templateName: template.name,
          category: template.category,
          language: template.language,
          content: template.fullText,
        );
        _scrollToBottom();
      },
    );
  }

  Future<void> _navigateToContactDetails() async {
    final updated = await Navigator.of(context).push<Contact>(
      MaterialPageRoute(
        builder: (_) => ContactDetailsScreen(
          contact: _contact,
          conversationId: widget.conversation.id,
          onContactUpdated: (newContact) {
            if (mounted) setState(() => _contact = newContact);
          },
        ),
      ),
    );
    if (updated != null && mounted) {
      setState(() => _contact = updated);
    }
  }

  Future<void> _handleUnsnooze() async {
    final convCubit = context.read<ConversationCubit>();
    final success = await context.read<ChatCubit>().toggleStatus('open');
    if (mounted && success) {
      convCubit.loadConversations();
      setState(() => _status = 'open');
    }
  }

  String? _allowedScope;
  bool _placing = false;

  Future<void> _checkWorkAccess() async {
    final user = context.read<AuthCubit>().currentUser;
    if (kIsWeb || user == null || _contact.id <= 0) {
      return;
    }
    final scope = CallScope(user.accountId, user.id);
    try {
      final allowed = await SimCallsRepository(scope, sl(), sl()).authorize();
      if (mounted) setState(() => _allowedScope = allowed ? scope.key : null);
    } catch (_) {
      // Never grant access from a failed check.
    }
  }

  Future<void> _handleChatCallTap() async {
    final user = context.read<AuthCubit>().currentUser;
    final phone = _contact.phoneNumber?.trim() ?? '';
    if (_placing || user == null || phone.isEmpty) return;
    final scope = CallScope(user.accountId, user.id);
    if (_allowedScope != scope.key) return;
    _placing = true;
    try {
      if (defaultTargetPlatform != TargetPlatform.android) {
        final allowed = await SimCallsRepository(scope, sl(), sl()).authorize();
        if (!mounted || !allowed || _allowedScope != scope.key) return;
        final uri = Uri(scheme: 'tel', path: phone);
        final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
        if (!ok && mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('تعذّر فتح تطبيق الهاتف')),
          );
        }
        return;
      }
      final api = SimCallsRepository(scope, sl(), sl());
      bool allowed = false;
      Set<String> modes = const {};
      try {
        final auth = await api.authorizeWithModes();
        allowed = auth.allowed;
        modes = auth.modes;
        if (!allowed) {
          if (mounted) setState(() => _allowedScope = null);
          return;
        }
      } on DioException catch (e) {
        if (e.response != null || e.type == DioExceptionType.cancel) rethrow;
      }
      final dialer = AndroidDialer(scope);
      if (!await dialer.phoneAccess()) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('اسمح بإذن الهاتف لاختيار الشريحة والاتصال')),
          );
        }
        return;
      }
      final isDefault = await dialer.isDefault();
      if (isDefault && (!modes.contains('advanced') || !await dialer.ready())) {
        if (mounted) {
          Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const CallsSettingsScreen()),
          );
        }
        return;
      }
      await api.checkSession();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final conversation = widget.conversation;
      final display = conversation.displayId ?? conversation.id;
      final accepted = await dialer.start(
        _contact.id,
        phone,
        conversationId:
            display > 0 && conversation.contact.id == _contact.id
                ? display
                : null,
        allowStandard: modes.contains('standard'),
        allowAdvanced: modes.contains('advanced'),
      );
      if (!accepted) throw StateError('Call not started');
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('لم تبدأ المكالمة')),
        );
      }
    } finally {
      _placing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return BlocConsumer<ChatCubit, ChatState>(
      listener: (context, state) {
        if (state.status.isNotEmpty && state.status != _status) {
          setState(() => _status = state.status);
        }
        if (state.messages.isEmpty) return;

        final newLastId = state.messages.last.id;
        final newCount = state.messages.length;
        final hasNewMessage = _lastMessageId != null &&
            !state.isLoadingOlder &&
            newCount > _lastMessageCount &&
            newLastId != _lastMessageId;

        if (widget.initialMessageId != null && !_hasInitialMessageScrolled) {
          final hasTarget = state.messages.any((m) => m.id == widget.initialMessageId);
          if (hasTarget) {
            _hasInitialMessageScrolled = true;
            _initialScrolled = true;
            _lastMessageId = newLastId;
            _lastMessageCount = newCount;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              _scrollToMessageById(widget.initialMessageId!);
            });
          }
        }

        if (!_initialScrolled && !state.isLoading && state.messages.isNotEmpty) {
          _initialScrolled = true;
          _lastMessageId = newLastId;
          _lastMessageCount = newCount;
          if (widget.initialMessageId == null) {
            _scrollToBottom(immediate: true);
          }
        } else if (hasNewMessage) {
          final addedCount = (newCount - _lastMessageCount).clamp(1, 99);
          _lastMessageId = newLastId;
          _lastMessageCount = newCount;
          final isNearBottom = !_scrollController.hasClients || _scrollController.position.pixels <= 80;
          if (isNearBottom) {
            _scrollToBottom();
          } else {
            // Do not force-scroll down when user is reading older messages; show badge instead
            setState(() {
              _unreadNewMessagesCount += addedCount;
              _showScrollToBottom = true;
            });
          }
        } else {
          _lastMessageId = newLastId;
          _lastMessageCount = newCount;
        }

        _maybeLoadOlderIfNotScrollable(state);
      },
      builder: (context, chatState) {
        final sourceInbox = context.select<ConversationCubit, Inbox?>(
          (c) => c.state.inboxes.where((i) => i.id == widget.conversation.inboxId).firstOrNull,
        ) ?? widget.conversation.inbox;
        final channel = widget.conversation.rawChannelType ?? sourceInbox?.channelType;
        final qr = channel == 'Channel::WhatsappBrowser' ||
            (channel == 'Channel::Api' &&
                (sourceInbox?.isWhatsAppQr == true ||
                    _legacyQrInboxId == widget.conversation.inboxId));
        final chatCubit = context.read<ChatCubit>();
        if (chatCubit.renderStopwatch.isRunning) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (chatCubit.renderStopwatch.isRunning) {
              chatCubit.renderStopwatch.stop();
              final ms = chatCubit.renderStopwatch.elapsedMilliseconds;
              final micro = chatCubit.renderStopwatch.elapsedMicroseconds;
              debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
              debugPrint('💬 [الشات Chat] الوقت الفعلي لظهور الرسائل على الشاشة:');
              debugPrint('👉 $ms مللي ثانية ($micro ميكروثانية)');
              debugPrint('━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━');
            }
          });
        }

        return Scaffold(
          backgroundColor: isDark ? AppColors.darkBackground : const Color(0xFFF3F4F6),
          appBar: ChatAppBar(
            conversation: widget.conversation,
            contact: _contact,
            status: _status,
            isMuted: _isMuted,
            isLoading: chatState.isLoading || chatState.isLoadingOlder,
            currentAssignee: _currentAssignee,
            onContactTap: _navigateToContactDetails,
            onUnsnoozeTap: _handleUnsnooze,
            onAssigneeTap: _showAssigneeSheet,
            onCollaboratorsTap: _showCollaboratorsSheet,
            onToggleResolveReopen: _toggleResolveReopen,
            onSnoozeOptionsTap: _showSnoozeOptions,
            onToggleMute: _toggleMute,
            onCopyLink: _copyConversationLink,
            onCannedResponsesTap: _showCannedResponses,
            onWorkflowShortcutsTap: _showWorkflowShortcutsSheet,
            onCallTap: (_allowedScope != null && _contact.phoneNumber?.trim().isNotEmpty == true)
                ? _handleChatCallTap
                : null,
          ),
          body: Column(
            children: [
              // Muted Conversation Banner
              if (_isMuted)
                ChatMutedBanner(onUnmute: _toggleMute),
              // Typing Indicator Banner
              if (chatState.typingUsers.isNotEmpty)
                Container(
                  padding: EdgeInsets.symmetric(horizontal: 16.w, vertical: 4.h),
                  color: Colors.blue.withValues(alpha: 0.1),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 12.r,
                        height: 12.r,
                        child: const CircularProgressIndicator(strokeWidth: 1.5),
                      ),
                      SizedBox(width: 8.w),
                      Text(
                        '${chatState.typingUsers.join(', ')} يكتب الآن...',
                        style: TextStyle(fontSize: 12.sp, color: Colors.blue, fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
              ChatTypingBanner(typingUsers: chatState.typingUsers),

              // Messages List + WhatsApp-style scroll-to-bottom button with unread badge
              Expanded(
                child: Stack(
                  children: [
                    chatState.isLoading && chatState.messages.isEmpty
                        ? const SizedBox.shrink()
                        : ChatMessageList(
                            messages: chatState.messages,
                            scrollController: _scrollController,
                            highlightedMessageId: _highlightedMessageId,
                            conversation: widget.conversation,
                            currentUser: context.read<AuthCubit>().currentUser,
                            onReply: _onReplyToMessage,
                            onForward: qr ? _forwardMessage : null,
                            onScrollToMessage: _scrollToMessageById,
                            messageKeyForId: _messageKeyForId,
                            onEditMessage: (m) => _showEditMessageDialog(context, m),
                            onDeleteMessage: (m) => _confirmAndDeleteMessage(context, m),
                            onReact: (m, emoji) => _onReactToMessage(m, emoji),
                            onViewReactions: (m) => _showReactionsBottomSheet(context, m),
                            onRetry: (m) => context.read<ChatCubit>().retryMessage(m),
                            onRefresh: () => context.read<ChatCubit>().loadPreviousMessages(),
                            onItemsCalculated: (items) => _lastListItems = items,
                            scheduledMessages: chatState.scheduledMessages,
                            onRescheduleScheduled: (item) async {
                              final newTime = await ScheduleMessageSheet.show(
                                context,
                                initialDateTime: item.scheduledAt,
                                isReschedule: true,
                              );
                              if (newTime == null || !context.mounted) return;
                              final err = await context
                                  .read<ChatCubit>()
                                  .rescheduleMessage(item.id, newTime);
                              if (err != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(err),
                                    backgroundColor: const Color(0xFFEF4444),
                                  ),
                                );
                              }
                            },
                            onCancelScheduled: (item) async {
                              final err = await context
                                  .read<ChatCubit>()
                                  .cancelScheduledMessage(item.id);
                              if (err != null && context.mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text(err),
                                    backgroundColor: const Color(0xFFEF4444),
                                  ),
                                );
                              }
                            },
                          ),
                    if (_showScrollToBottom || _unreadNewMessagesCount > 0)
                      PositionedDirectional(
                        end: 16.w,
                        bottom: 14.h,
                        child: _buildScrollToBottomButton(isDark),
                      ),
                  ],
                ),
              ),

              // Bottom Area: AI Agent Takeover Banner IN PLACE OF Chat Composer when bot is handling
              Builder(
                builder: (context) {
                  final convCubit = context.read<ConversationCubit>();
                  final inboxes = context.select<ConversationCubit, List<Inbox>>(
                    (c) => c.state.inboxes,
                  );
                  final matchingInbox = inboxes
                      .where((i) => i.id == widget.conversation.inboxId)
                      .firstOrNull;

                  final resolvedChannelType =
                      (matchingInbox != null && matchingInbox.channelType.isNotEmpty)
                          ? matchingInbox.channelType
                          : widget.conversation.channelType;

                  final rawName = widget.conversation.inboxName?.trim();
                  final parsedName = widget.conversation.inbox?.name.trim();
                  final matchingName = matchingInbox?.name.trim();
                  final channelName =
                      (rawName != null && rawName.isNotEmpty)
                          ? rawName
                          : (parsedName != null && parsedName.isNotEmpty)
                              ? parsedName
                              : (matchingName != null && matchingName.isNotEmpty)
                                  ? matchingName
                                  : (resolvedChannelType.toLowerCase().contains('whatsapp')
                                      ? 'WhatsApp'
                                      : resolvedChannelType);

                  final isAiHandling = _isAiAgentHandling(widget.conversation, chatState.messages);
                  if (isAiHandling) {
                    final aiAgentName = _getAiAgentName(widget.conversation, chatState.messages);

                    return ChatAiTakeoverArea(
                      channelName: channelName,
                      aiAgentName: aiAgentName,
                      isTakingOver: _isTakingOver,
                      onTakeover: _handleTakeover,
                    );
                  }

                  final workspaceAgents = convCubit.state.agents;

                  return ChatComposer(
                    key: _composerKey,
                    conversationId: widget.conversation.id,
                    isSending: chatState.isSending,
                    isScheduling: chatState.isScheduling,
                    channelName: channelName,
                    channelType: resolvedChannelType,
                    canReply: widget.conversation.canReply,
                    cannedResponses: chatState.cannedResponses,
                    agents: workspaceAgents,
                    replyingToMessage: _replyingToMessage,
                    onCancelReply: () => setState(() => _replyingToMessage = null),
                    onOpenCannedResponses: _showCannedResponses,
                    onOpenTemplates: _showTemplatesDialog,
                    onSchedule: (requestId, scheduledAt, text, attachments, inReplyToId) async {
                      final err = await context.read<ChatCubit>().scheduleMessage(
                        requestId: requestId,
                        scheduledAt: scheduledAt,
                        content: text,
                        attachmentPaths: attachments,
                        inReplyToId: inReplyToId,
                      );
                      if (err == null && mounted) {
                        setState(() => _replyingToMessage = null);
                      }
                      return err;
                    },
                    onSend: (text, isPrivate, attachments, [inReplyToId]) {
                      context.read<ChatCubit>().sendMessage(
                        content: text,
                        isPrivate: isPrivate,
                        attachmentPaths: attachments,
                        inReplyToId: inReplyToId,
                      );
                      setState(() => _replyingToMessage = null);
                      _scrollToBottom();
                    },
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}
