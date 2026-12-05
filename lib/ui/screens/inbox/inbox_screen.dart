import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:message_pro/core/constants/app_colors.dart';
import 'package:message_pro/core/localization/app_localizations.dart';
import 'package:message_pro/data/models/conversation.dart';
import 'package:message_pro/logic/conversation/conversation_cubit.dart';
import 'package:message_pro/logic/conversation/conversation_state.dart';
import 'package:message_pro/ui/widgets/break_countdown_banner.dart';
import 'package:message_pro/ui/widgets/app_bar_progress_bar.dart';
import '../contacts/add_contact_screen.dart';
import 'widgets/inbox_screen_header.dart';
import 'widgets/inbox_filter_drawer.dart';
import 'widgets/filter_dropdown_modal.dart';
import 'widgets/workspaces_bottom_sheet.dart';
import 'widgets/conversation_action_sheet.dart';
import 'widgets/content/inbox_segment_tab_bar.dart';
import 'widgets/content/inbox_active_filter_bar.dart';
import 'widgets/content/inbox_conversations_list_view.dart';
import 'widgets/content/conversation_advanced_filters_sheet.dart';

/// Clean, decomposed Inbox Screen orchestrating header, active filter bar, segment tab bar, and conversations list.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key});

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final ScrollController _scrollController = ScrollController();

  String _activeSegment = 'all';
  String _selectedStatus = 'all';
  String _sortBy = 'newest';
  bool _unrepliedOnly = false;

  bool _isSearching = false;
  final TextEditingController _searchController = TextEditingController();
  Timer? _searchDebounce;
  List<Conversation> _searchResults = [];
  bool _isSearchingServer = false;

  String _activeKey = 'all';
  int _lastAutoPaginatedPage = -1;
  int _autoPaginateAttempts = 0;
  static const int _maxAutoPaginateAttempts = 6;
  bool _pendingScrollToTop = false;

  List<Conversation>? _stageFilterSource;
  List<Conversation>? _stageFilteredConversations;
  int? _stageFilterId;
  List<Conversation>? _unrepliedFilterSource;
  List<Conversation>? _unrepliedConversations;
  String? _unrepliedStatus;
  List<Conversation>? _searchSource;
  List<Conversation>? _searchServerResults;
  String? _searchCacheQuery;
  List<Conversation>? _searchConversations;
  List<Conversation>? _sortSource;
  List<Conversation>? _sortedConversations;
  String? _sortCacheMode;
  bool? _sortCachePinsFirst;

  static final RegExp _invisibleBidiPattern = RegExp(
    r'[\u200B-\u200F\u202A-\u202E\u2066-\u2069]',
  );
  static final RegExp _arabicDiacriticsPattern = RegExp(
    r'[\u064B-\u065F\u0670]',
  );
  static final RegExp _arabicAlefPattern = RegExp(r'[أإآٱ]');
  static final RegExp _phoneSeparatorsPattern = RegExp(r'[\s\-\(\)\.]');
  static final RegExp _digitsPattern = RegExp(r'^\+?[0-9]+$');

  void _scrollToTop() {
    if (_scrollController.hasClients && _scrollController.offset > 0) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  void initState() {
    super.initState();
    _scrollController.addListener(_onScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final cubit = context.read<ConversationCubit>();
      if (cubit.state.conversations.isEmpty && !cubit.state.isLoading) {
        cubit.loadConversations();
      }
    });
  }

  String _stripInvisibleBidi(String s) {
    return s.replaceAll(_invisibleBidiPattern, '');
  }

  String _normalizeArabic(String s) {
    return _stripInvisibleBidi(s)
        .replaceAll(_arabicDiacriticsPattern, '')
        .replaceAll(_arabicAlefPattern, 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .toLowerCase()
        .trim();
  }

  String _normalizeSearchQueryForServer(String raw) {
    final visible = _stripInvisibleBidi(raw).trim();
    final cleaned = visible.replaceAll(_phoneSeparatorsPattern, '');
    if (cleaned.length >= 5 && _digitsPattern.hasMatch(cleaned)) {
      if (cleaned.startsWith('00') && cleaned.length > 7) {
        return '+${cleaned.substring(2)}';
      }
      return cleaned;
    }
    return visible;
  }

  bool _isUnreplied(Conversation c, String activeStatusFilter) {
    return c.isUnreplied(activeStatusFilter: activeStatusFilter);
  }

  List<Conversation> _getStageFilteredConversations(ConversationState state) {
    if (identical(_stageFilterSource, state.conversations) &&
        _stageFilterId == state.selectedLifecycleStageId &&
        _stageFilteredConversations != null) {
      return _stageFilteredConversations!;
    }
    _stageFilterSource = state.conversations;
    _stageFilterId = state.selectedLifecycleStageId;
    final stageId = state.selectedLifecycleStageId;
    _stageFilteredConversations = stageId == null
        ? state.conversations
        : state.conversations
              .where((conversation) {
                final currentStageId =
                    conversation.effectiveLifecycleStage?.id ??
                    conversation.lifecycleStage?.id;
                return currentStageId == stageId;
              })
              .toList(growable: false);
    return _stageFilteredConversations!;
  }

  List<Conversation> _getUnrepliedConversations(
    List<Conversation> conversations,
    String status,
  ) {
    if (identical(_unrepliedFilterSource, conversations) &&
        _unrepliedStatus == status &&
        _unrepliedConversations != null) {
      return _unrepliedConversations!;
    }
    _unrepliedFilterSource = conversations;
    _unrepliedStatus = status;
    _unrepliedConversations = conversations
        .where((conversation) => _isUnreplied(conversation, status))
        .toList(growable: false);
    return _unrepliedConversations!;
  }

  List<Conversation> _getSearchConversations(
    ConversationState state,
    String query,
  ) {
    if (identical(_searchSource, state.conversations) &&
        identical(_searchServerResults, _searchResults) &&
        _searchCacheQuery == query &&
        _searchConversations != null) {
      return _searchConversations!;
    }

    _searchSource = state.conversations;
    _searchServerResults = _searchResults;
    _searchCacheQuery = query;
    final combined = <int, Conversation>{
      for (final conversation in _searchResults) conversation.id: conversation,
    };
    final cleanQueryDigits = _stripInvisibleBidi(
      query,
    ).replaceAll(_phoneSeparatorsPattern, '');
    final isPhoneQuery =
        cleanQueryDigits.length >= 5 &&
        _digitsPattern.hasMatch(cleanQueryDigits);
    final queryDigitsNoPlus = cleanQueryDigits.replaceAll('+', '');
    final normalizedQuery = _normalizeArabic(query);

    for (final conversation in state.conversations) {
      if (combined.containsKey(conversation.id)) continue;
      final name = conversation.contact.name.toLowerCase();
      final normalizedName = _normalizeArabic(conversation.contact.name);
      final messageSnippet = (conversation.lastMessage?.content ?? '')
          .toLowerCase();
      final normalizedSnippet = _normalizeArabic(
        conversation.lastMessage?.content ?? '',
      );
      final email = (conversation.contact.email ?? '').toLowerCase();
      final phone = (conversation.contact.phoneNumber ?? '').toLowerCase();
      final phoneDigits = phone
          .replaceAll(_phoneSeparatorsPattern, '')
          .replaceAll('+', '');
      final phoneMatches =
          phone.contains(query) ||
          (isPhoneQuery &&
              phoneDigits.isNotEmpty &&
              (phoneDigits.contains(queryDigitsNoPlus) ||
                  queryDigitsNoPlus.endsWith(phoneDigits)));
      if (name.contains(query) ||
          normalizedName.contains(normalizedQuery) ||
          messageSnippet.contains(query) ||
          normalizedSnippet.contains(normalizedQuery) ||
          email.contains(query) ||
          phoneMatches) {
        combined[conversation.id] = conversation;
      }
    }
    _searchConversations = combined.values.toList(growable: false);
    return _searchConversations!;
  }

  List<Conversation> _sortConversations(
    List<Conversation> conversations, {
    required bool pinsFirst,
    required bool isSearch,
  }) {
    final sortMode = '${_sortBy}_$isSearch';
    if (identical(_sortSource, conversations) &&
        _sortCacheMode == sortMode &&
        _sortCachePinsFirst == pinsFirst &&
        _sortedConversations != null) {
      return _sortedConversations!;
    }
    _sortSource = conversations;
    _sortCacheMode = sortMode;
    _sortCachePinsFirst = pinsFirst;
    _sortedConversations = List<Conversation>.of(conversations)
      ..sort((a, b) {
        if (pinsFirst && a.isPinned != b.isPinned) {
          return a.isPinned ? -1 : 1;
        }
        return _sortBy == 'oldest'
            ? a.updatedAt.compareTo(b.updatedAt)
            : b.updatedAt.compareTo(a.updatedAt);
      });
    return _sortedConversations!;
  }

  void _onScroll() {
    if (_scrollController.hasClients) {
      final maxScroll = _scrollController.position.maxScrollExtent;
      final currentScroll = _scrollController.position.pixels;
      if (currentScroll >= (maxScroll - 250)) {
        context.read<ConversationCubit>().loadMoreConversations();
      }
    }
  }

  void _onSearchChanged(String query) {
    _searchDebounce?.cancel();
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      setState(() {
        _searchResults = [];
        _isSearchingServer = false;
      });
      return;
    }

    setState(() {
      _searchResults = [];
    });

    _searchDebounce = Timer(const Duration(milliseconds: 900), () async {
      setState(() => _isSearchingServer = true);
      try {
        final serverQuery = _normalizeSearchQueryForServer(trimmed);
        var res = await context.read<ConversationCubit>().searchConversations(
          serverQuery,
        );
        // If server returned empty for Arabic query with hamza/tashkeel, retry normalized
        final arabicNorm = _normalizeArabic(serverQuery);
        final shouldRetryArabic =
            res.fold((_) => false, (l) => l.isEmpty) &&
            arabicNorm.isNotEmpty &&
            arabicNorm != serverQuery.toLowerCase();
        if (shouldRetryArabic &&
            mounted &&
            _searchController.text.trim() == trimmed) {
          res = await context.read<ConversationCubit>().searchConversations(
            arabicNorm,
          );
        }
        if (!mounted || _searchController.text.trim() != trimmed) return;
        res.fold(
          (_) => setState(() => _isSearchingServer = false),
          (list) => setState(() {
            _searchResults = list;
            _isSearchingServer = false;
          }),
        );
      } catch (_) {
        if (mounted && _searchController.text.trim() == trimmed) {
          setState(() => _isSearchingServer = false);
        }
      }
    });
  }

  @override
  void dispose() {
    _scrollController.removeListener(_onScroll);
    _scrollController.dispose();
    _searchDebounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _onSegmentChanged(String segment) {
    setState(() {
      _activeSegment = segment;
      _pendingScrollToTop = true;
    });
    _scrollToTop();
    final cubit = context.read<ConversationCubit>();
    if (segment == 'all') {
      cubit.selectDrawerFilter(assigneeType: 'all');
    } else if (segment == 'mine') {
      cubit.selectDrawerFilter(assigneeType: 'me');
    } else if (segment == 'unassigned') {
      cubit.selectDrawerFilter(assigneeType: 'unassigned');
    } else if (segment == 'collaborating') {
      cubit.selectDrawerFilter(assigneeType: 'collaborating');
    }
  }

  void _onSelectDrawerItem(String key, String label) {
    setState(() {
      _activeKey = key;
      _pendingScrollToTop = true;
      if (key == 'all') _activeSegment = 'all';
      if (key == 'mine') _activeSegment = 'mine';
      if (key == 'unassigned') _activeSegment = 'unassigned';
      if (key == 'collaborating') _activeSegment = 'collaborating';
    });

    final cubit = context.read<ConversationCubit>();
    if (key == 'mine') {
      cubit.selectDrawerFilter(assigneeType: 'me');
    } else if (key == 'all') {
      cubit.selectDrawerFilter(assigneeType: 'all');
    } else if (key == 'unassigned') {
      cubit.selectDrawerFilter(assigneeType: 'unassigned');
    } else if (key == 'collaborating') {
      cubit.selectDrawerFilter(assigneeType: 'collaborating');
    } else if (key.startsWith('inbox_')) {
      final id = int.tryParse(key.replaceFirst('inbox_', ''));
      cubit.setInboxFilter(id);
    } else if (key.startsWith('label_')) {
      final lbl = key.replaceFirst('label_', '');
      cubit.setLabelFilter(lbl);
    } else if (key.startsWith('stage_')) {
      final id = int.tryParse(key.replaceFirst('stage_', ''));
      cubit.setLifecycleStageFilter(id);
    }

    if (_scaffoldKey.currentState?.isDrawerOpen == true) {
      Navigator.of(context).pop();
    }
  }

  String _formatFilterDropdownLabel(BuildContext context) {
    final l10n = context.l10n;
    String statusStr = l10n.all;
    if (_selectedStatus == 'open') statusStr = l10n.open;
    if (_selectedStatus == 'closed' || _selectedStatus == 'resolved') {
      statusStr = l10n.closed;
    }
    if (_selectedStatus == 'snoozed') {
      statusStr = l10n.snoozed;
    }

    final sortStr = _sortBy == 'newest' ? l10n.newest : l10n.oldest;
    return l10n.isArabic ? '$statusStr، $sortStr' : '$statusStr, $sortStr';
  }

  void _showFilterDropdownModal() {
    FilterDropdownModal.show(
      context: context,
      selectedStatus: _selectedStatus,
      sortBy: _sortBy,
      onStatusChanged: (val) {
        setState(() {
          _selectedStatus = val;
          _autoPaginateAttempts = 0;
          _lastAutoPaginatedPage = -1;
          _pendingScrollToTop = true;
        });
        _scrollToTop();
        final cubitStatus = val == 'closed' ? 'resolved' : val;
        context.read<ConversationCubit>().setStatus(cubitStatus);
      },
      onSortChanged: (val) {
        setState(() {
          _sortBy = val;
          _autoPaginateAttempts = 0;
          _lastAutoPaginatedPage = -1;
          _pendingScrollToTop = true;
        });
        _scrollToTop();
        context.read<ConversationCubit>().setSortBy(val);
      },
      onAdvancedFiltersTap: () {
        ConversationAdvancedFiltersSheet.show(
          context: context,
          activeKey: _activeKey,
          onSelectFilter: _onSelectDrawerItem,
        );
      },
    );
  }

  void _showActionSheet(Conversation conv) {
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final cubit = context.read<ConversationCubit>();

    ConversationActionSheet.show(
      context: context,
      conversation: conv,
      onToggleResolve: () async {
        final nextStatus = conv.status == 'resolved' ? 'open' : 'resolved';
        final res = await cubit.toggleConversationStatus(conv.id, nextStatus);
        if (mounted) {
          res.fold(
            (_) => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic
                      ? 'تعذر تحديث حالة المحادثة'
                      : 'Failed to update conversation status',
                ),
                backgroundColor: Colors.red,
              ),
            ),
            (_) => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  nextStatus == 'resolved'
                      ? (isArabic
                            ? 'تم حل وإغلاق المحادثة'
                            : 'Conversation marked as resolved')
                      : (isArabic
                            ? 'تمت إعادة فتح المحادثة'
                            : 'Conversation reopened'),
                ),
                duration: const Duration(seconds: 2),
              ),
            ),
          );
        }
      },
      onSnooze: () async {
        final res = await cubit.toggleConversationStatus(conv.id, 'snoozed');
        if (mounted) {
          res.fold(
            (_) => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic
                      ? 'تعذر تأجيل المحادثة'
                      : 'Failed to snooze conversation',
                ),
                backgroundColor: Colors.red,
              ),
            ),
            (_) => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic ? 'تم تأجيل المحادثة' : 'Conversation snoozed',
                ),
                duration: const Duration(seconds: 2),
              ),
            ),
          );
        }
      },
      onToggleMute: () async {
        if (conv.muted) {
          await cubit.unmuteConversation(conv.id);
        } else {
          await cubit.muteConversation(conv.id);
        }
      },
      onTogglePin: () async {
        final nextPinned = !conv.isPinned;
        final res = await cubit.togglePinConversation(conv.id);
        if (mounted) {
          res.fold(
            (_) => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  isArabic
                      ? 'تعذر تثبيت/إلغاء تثبيت المحادثة'
                      : 'Failed to pin/unpin conversation',
                ),
                backgroundColor: Colors.red,
              ),
            ),
            (_) => ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  nextPinned
                      ? (isArabic
                            ? 'تم تثبيت المحادثة في الأعلى'
                            : 'Conversation pinned to top')
                      : (isArabic
                            ? 'تم إلغاء تثبيت المحادثة'
                            : 'Conversation unpinned'),
                ),
                duration: const Duration(seconds: 2),
              ),
            ),
          );
        }
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isArabic = Localizations.localeOf(context).languageCode == 'ar';
    final bgColor = isDark
        ? AppColors.darkBackground
        : AppColors.lightBackground;
    final textPrimary = isDark
        ? AppColors.textLightPrimary
        : AppColors.textDarkPrimary;
    final textSecondary = isDark
        ? AppColors.textLightSecondary
        : AppColors.textDarkSecondary;

    return Scaffold(
      key: _scaffoldKey,
      drawer: const InboxFilterDrawer(),
      backgroundColor: bgColor,
      body: SafeArea(
        child: Column(
          children: [
            InboxScreenHeader(
              isSearching: _isSearching,
              searchController: _searchController,
              onOpenDrawer: () => _scaffoldKey.currentState?.openDrawer(),
              onWorkspacesTap: () {
                WorkspacesBottomSheet.show(
                  context,
                  onWorkspaceSwitched: () {
                    setState(() {
                      _activeSegment = 'all';
                      _activeKey = 'all';
                      _selectedStatus = 'all';
                    });
                  },
                );
              },
              onAddContactTap: () {
                Navigator.of(context).push(
                  MaterialPageRoute(builder: (_) => const AddContactScreen()),
                );
              },
              onStartSearch: () => setState(() => _isSearching = true),
              onCloseSearch: () {
                _searchDebounce?.cancel();
                setState(() {
                  _isSearching = false;
                  _searchController.clear();
                  _searchResults = [];
                  _isSearchingServer = false;
                });
              },
              onSearchChanged: _onSearchChanged,
              onClearSearch: () {
                _searchController.clear();
                _searchDebounce?.cancel();
                setState(() {
                  _searchResults = [];
                  _isSearchingServer = false;
                });
              },
            ),

            const BreakCountdownBanner(),

            if (!_isSearching)
              InboxActiveFilterBar(isDark: isDark, isArabic: isArabic),

            if (!_isSearching)
              InboxSegmentTabBar(
                activeSegment: _activeSegment,
                onSegmentChanged: _onSegmentChanged,
                isDark: isDark,
                isArabic: isArabic,
              ),

            // Secondary Filter Row
            if (!_isSearching)
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    InkWell(
                      onTap: _showFilterDropdownModal,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 6,
                        ),
                        child: Row(
                          children: [
                            Text(
                              _formatFilterDropdownLabel(context),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: textPrimary,
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.keyboard_arrow_down_rounded,
                              size: 16,
                              color: textSecondary,
                            ),
                          ],
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Transform.scale(
                          scale: 0.8,
                          child: Switch(
                            value: _unrepliedOnly,
                            activeThumbColor: AppColors.primary,
                            onChanged: (val) {
                              setState(() {
                                _unrepliedOnly = val;
                                _autoPaginateAttempts = 0;
                                _lastAutoPaginatedPage = -1;
                                _pendingScrollToTop = true;
                              });
                              _scrollToTop();
                              context
                                  .read<ConversationCubit>()
                                  .setUnrepliedOnly(val);
                            },
                          ),
                        ),
                        Text(
                          context.l10n.unreplied,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                            color: textSecondary,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

            // Live progress bar directly above conversations
            BlocSelector<ConversationCubit, ConversationState, bool>(
              selector: (s) => s.isLoading || s.isLoadingMore,
              builder: (context, isBusy) =>
                  LinearHeaderLoader(isLoading: isBusy || _isSearchingServer),
            ),

            // Conversations List View
            Expanded(
              child: BlocBuilder<ConversationCubit, ConversationState>(
                builder: (context, state) {
                  final cubit = context.read<ConversationCubit>();
                  var conversations = _getStageFilteredConversations(state);

                  if (_unrepliedOnly) {
                    conversations = _getUnrepliedConversations(
                      conversations,
                      state.status,
                    );
                    if (conversations.length < 10 &&
                        state.hasMore &&
                        !state.isLoadingMore &&
                        !state.isLoading &&
                        state.errorMessage == null &&
                        _autoPaginateAttempts < _maxAutoPaginateAttempts &&
                        _lastAutoPaginatedPage != state.page) {
                      _lastAutoPaginatedPage = state.page;
                      _autoPaginateAttempts++;
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          context
                              .read<ConversationCubit>()
                              .loadMoreConversations();
                        }
                      });
                    }
                  } else {
                    _lastAutoPaginatedPage = -1;
                    _autoPaginateAttempts = 0;
                  }

                  final isAllTab =
                      _activeSegment == 'all' || state.assigneeType == 'all';
                  final isSearching =
                      _isSearching && _searchController.text.trim().isNotEmpty;
                  if (isSearching) {
                    conversations = _getSearchConversations(
                      state,
                      _searchController.text.toLowerCase().trim(),
                    );
                  }
                  conversations = _sortConversations(
                    conversations,
                    pinsFirst: !isSearching && isAllTab,
                    isSearch: isSearching,
                  );

                  if (_pendingScrollToTop &&
                      !state.isLoading &&
                      conversations.isNotEmpty) {
                    _pendingScrollToTop = false;
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) _scrollToTop();
                    });
                  }

                  return InboxConversationsListView(
                    conversations: conversations,
                    scrollController: _scrollController,
                    onRefresh: () => cubit.loadConversations(),
                    onLongPress: _showActionSheet,
                    isLoading: state.isLoading,
                    isLoadingMore: state.isLoadingMore,
                    errorMessage: state.errorMessage,
                    onRetry: () => cubit.loadConversations(),
                    isSearching: _isSearching,
                    searchQuery: _searchController.text.trim(),
                    isDark: isDark,
                    isArabic: isArabic,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
