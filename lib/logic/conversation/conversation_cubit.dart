import 'dart:async';
import 'package:flutter/widgets.dart';
import 'package:dartz/dartz.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../core/error/failures.dart';
import '../../core/network/websocket_client.dart';
import '../../core/services/performance_service.dart';
import '../../core/storage/secure_storage_service.dart';
import '../../core/utils/request_generation.dart';
import '../../data/models/contact.dart';
import '../../data/models/conversation.dart';
import '../../data/models/conversation_filter_options.dart';
import '../../data/models/message.dart';
import '../../data/repositories/conversation_repository.dart';
import 'conversation_state.dart';
import 'handlers/conversation_realtime_handler.dart';
import 'services/conversation_batch_merger.dart';
import 'services/conversation_filter_helper.dart';

/// Cubit responsible for orchestrating conversation lists, filtering, pagination, and actions.
/// Follows SOLID principles by delegating real-time WebSocket events to [ConversationRealtimeHandler]
/// and filter/sorting logic to [ConversationFilterHelper].
class ConversationCubit extends Cubit<ConversationState> {
  final IConversationRepository repo;
  final ActionCableClient ws;
  final SecureStorageService _storage;
  final Stopwatch renderStopwatch = Stopwatch();
  final RequestGeneration _conversationRequests = RequestGeneration();
  late final ConversationRealtimeHandler _realtimeHandler;
  late final Future<void> _initializationFuture;
  int? _initializedWorkspaceId;

  static const Duration _realtimeBatchWindow = Duration(milliseconds: 80);
  final Map<int, Conversation> _pendingConvUpdates = {};
  final Set<int> _pendingMoveToTopIds = {};
  final Set<int> _fetchingMissingConvIds = {};
  Timer? _batchFlushTimer;
  DateTime? _lastImmediateEmitAt;

  ConversationCubit({
    required this.repo,
    required this.ws,
    SecureStorageService? storage,
  }) : _storage = storage ?? SecureStorageService(),
       super(const ConversationState()) {
    _realtimeHandler = ConversationRealtimeHandler(ws: ws, storage: _storage);
    _initializationFuture = _init();
  }

  @override
  void emit(ConversationState state) {
    if (!isClosed) {
      super.emit(state);
    }
  }

  // --- Initialization & Realtime ---

  Future<void> _init() async {
    try {
      final activeId = await _storage.getActiveAccountId();
      _realtimeHandler.activeAccountId = activeId;
    } catch (_) {}
    _listenToRealtime();
    await Future.wait([
      loadAuxiliaryData(),
      loadFilterOptions(),
      loadConversations(),
    ]);
    _initializedWorkspaceId = _realtimeHandler.activeAccountId;
  }

  void _listenToRealtime() {
    _realtimeHandler.startListening(
      onConversationCreated: _handleConversationCreated,
      onConversationUpdated: _handleConversationUpdated,
      onConversationRead: _handleConversationRead,
      onMessageCreated: _handleMessageCreated,
      onPinsChanged: () => loadConversations(refresh: false),
      onReconnected: _handleReconnected,
    );
  }

  void _enqueueRealtimeConversation(
    Conversation conv, {
    bool moveToTop = false,
  }) {
    final now = DateTime.now();
    final canEmitImmediately =
        (_batchFlushTimer == null || !_batchFlushTimer!.isActive) &&
        (_lastImmediateEmitAt == null ||
            now.difference(_lastImmediateEmitAt!) >= _realtimeBatchWindow);

    if (canEmitImmediately) {
      _lastImmediateEmitAt = now;
      _applyConversationBatch({conv.id: conv}, moveToTop: moveToTop);
      // Open a trailing batch window so rapid bursts coalesce into one emit
      _batchFlushTimer = Timer(_realtimeBatchWindow, _flushPendingUpdates);
      return;
    }

    _pendingConvUpdates[conv.id] = conv;
    if (moveToTop) _pendingMoveToTopIds.add(conv.id);
    _batchFlushTimer ??= Timer(_realtimeBatchWindow, _flushPendingUpdates);
    if (!_batchFlushTimer!.isActive) {
      _batchFlushTimer = Timer(_realtimeBatchWindow, _flushPendingUpdates);
    }
  }

  void _flushPendingUpdates() {
    _batchFlushTimer = null;
    if (isClosed || _pendingConvUpdates.isEmpty) return;
    final batch = Map<int, Conversation>.from(_pendingConvUpdates);
    _pendingConvUpdates.clear();
    final moveToTopIds = Set<int>.from(_pendingMoveToTopIds);
    _pendingMoveToTopIds.clear();
    _lastImmediateEmitAt = DateTime.now();
    _applyConversationBatch(batch, moveToTopIds: moveToTopIds);
  }

  void _applyConversationBatch(
    Map<int, Conversation> batch, {
    bool moveToTop = true,
    Set<int>? moveToTopIds,
  }) {
    if (batch.isEmpty || isClosed) return;
    final idsToMove =
        moveToTopIds ?? (moveToTop ? batch.keys.toSet() : const <int>{});
    final merged = ConversationBatchMerger.merge(
      current: state.conversations,
      updates: batch,
      moveToTopIds: idsToMove,
    );

    emit(state.copyWith(conversations: merged));
  }

  Conversation? _findConversationById(int convId) {
    final pending = _pendingConvUpdates[convId];
    if (pending != null) return pending;
    for (final c in state.conversations) {
      if (c.id == convId) return c;
    }
    return null;
  }

  void _handleConversationCreated(Conversation conv) {
    if (!ConversationFilterHelper.matchesStatusFilter(conv, state.status))
      return;
    if (_findConversationById(conv.id) == null) {
      _enqueueRealtimeConversation(conv, moveToTop: true);
    }
  }

  void _handleConversationUpdated(Conversation conv, bool hasExplicitPin) {
    final existing = _findConversationById(conv.id);
    if (existing == null) {
      if (ConversationFilterHelper.matchesStatusFilter(conv, state.status)) {
        if (conv.contact.id == 0 || conv.lastMessage == null) {
          _fetchAndInsertMissingConversation(conv.id, conv.lastMessage);
        } else {
          _enqueueRealtimeConversation(conv, moveToTop: true);
        }
      }
      return;
    }
    final merged = conv.copyWith(
      isPinned: hasExplicitPin ? conv.isPinned : existing.isPinned,
      lastMessage: conv.lastMessage ?? existing.lastMessage,
    );
    if (conv.status != existing.status) {
      _pendingConvUpdates.remove(merged.id);
      _pendingMoveToTopIds.remove(merged.id);
      _applyConversationBatch({merged.id: merged}, moveToTop: false);
      return;
    }
    _enqueueRealtimeConversation(merged, moveToTop: false);
  }

  void markConversationAsRead(int convId) {
    if (convId <= 0) return;
    _handleConversationRead(convId);
    repo.markAsRead(convId);
  }

  void _handleConversationRead(int convId) {
    final updated = state.conversations.map((c) {
      if (c.id == convId) {
        return c.copyWith(unreadCount: 0);
      }
      return c;
    }).toList();
    if (_pendingConvUpdates.containsKey(convId)) {
      _pendingConvUpdates[convId] = _pendingConvUpdates[convId]!.copyWith(
        unreadCount: 0,
      );
    }
    emit(state.copyWith(conversations: updated));
  }

  void _handleMessageCreated(
    int convId,
    Message? message,
    Map<String, dynamic> rawPayload,
  ) {
    final existing = _findConversationById(convId);
    if (existing != null) {
      final isIncoming =
          rawPayload['message_type'] == 0 ||
          rawPayload['message_type']?.toString().toLowerCase() == 'incoming';
      final isPublicReply =
          message != null &&
          !message.isPrivateNote &&
          !message.isActivity &&
          (message.isOutgoing || message.isTemplate);
      final isPublicMsg =
          message != null && !message.isPrivateNote && !message.isActivity;
      final updated = existing.copyWith(
        lastMessage: message ?? existing.lastMessage,
        lastPublicMessage: isPublicMsg ? message : existing.lastPublicMessage,
        clearWaitingSince: isPublicReply,
        unreadCount: existing.unreadCount + (isIncoming ? 1 : 0),
        updatedAt: message?.createdAt ?? DateTime.now(),
      );
      _enqueueRealtimeConversation(updated, moveToTop: true);
    } else if (rawPayload['conversation'] is Map) {
      try {
        final newConv = Conversation.fromJson(
          Map<String, dynamic>.from(rawPayload['conversation']),
        );
        if (!_realtimeHandler.isEventForCurrentAccount(
          rawPayload,
          newConv.accountId,
        ))
          return;
        if (newConv.id > 0 &&
            ConversationFilterHelper.matchesStatusFilter(
              newConv,
              state.status,
            )) {
          if (_findConversationById(newConv.id) == null) {
            _enqueueRealtimeConversation(
              message != null
                  ? newConv.copyWith(lastMessage: message)
                  : newConv,
              moveToTop: true,
            );
          }
        }
      } catch (_) {}
    } else {
      // Conversation is not loaded in the current page yet; fetch it so the UI updates without manual refresh.
      _fetchAndInsertMissingConversation(convId, message);
    }
  }

  Future<void> _fetchAndInsertMissingConversation(
    int convId,
    Message? message,
  ) async {
    if (convId <= 0 || _fetchingMissingConvIds.contains(convId) || isClosed) {
      return;
    }
    _fetchingMissingConvIds.add(convId);
    try {
      final res = await repo.getConversation(convId);
      if (isClosed) return;
      res.fold((_) {}, (conv) {
        if (conv.id > 0 &&
            ConversationFilterHelper.matchesStatusFilter(conv, state.status) &&
            _findConversationById(conv.id) == null) {
          _enqueueRealtimeConversation(
            message != null ? conv.copyWith(lastMessage: message) : conv,
            moveToTop: true,
          );
        }
      });
    } finally {
      _fetchingMissingConvIds.remove(convId);
    }
  }

  void _handleReconnected() async {
    final accId = await _storage.getActiveAccountId();
    _realtimeHandler.activeAccountId = accId;
    loadAuxiliaryData();
    loadFilterOptions();
    if (state.conversations.isEmpty) {
      loadConversations(refresh: false);
      return;
    }
    await _syncOnReconnect();
  }

  Future<void> _syncOnReconnect() async {
    if (isClosed) return;
    final result = await repo.getConversations(
      status: state.status,
      assigneeType: state.assigneeType,
      inboxId: state.selectedInboxId,
      teamId: state.selectedTeamId,
      label: state.selectedLabel,
      assigneeId: state.selectedAssigneeId,
      assigneeAgentBotId: state.selectedAssigneeAgentBotId,
      lifecycleStageId: state.selectedLifecycleStageId,
      sortBy: state.apiSortBy,
      unrepliedOnly: state.unrepliedOnly,
      page: 1,
    );
    if (isClosed) return;
    result.fold((_) {}, (freshPage1) {
      if (isClosed) return;
      final mergedMap = <int, Conversation>{
        for (final c in state.conversations) c.id: c,
      };
      for (final c in freshPage1) {
        mergedMap[c.id] = c;
      }
      emit(
        state.copyWith(
          conversations: mergedMap.values.toList(),
          errorMessage: null,
        ),
      );
    });
  }

  // --- Auxiliary & Filter Options ---

  Future<void> loadAuxiliaryData() async {
    final inboxesFuture = repo.fetchInboxes();
    final labelsFuture = repo.fetchLabels();
    final teamsFuture = repo.fetchTeams();
    final stagesFuture = repo.fetchLifecycleStages();

    final inboxesRes = await inboxesFuture;
    final labelsRes = await labelsFuture;
    final teamsRes = await teamsFuture;
    final stagesRes = await stagesFuture;

    if (isClosed) return;

    final inboxes = inboxesRes.getOrElse(() => []);
    final labels = labelsRes.getOrElse(() => []);
    final teams = teamsRes.getOrElse(() => []);
    final stages = stagesRes.getOrElse(() => []);

    final agentsRes = await repo.fetchAssignableAgents(
      inboxIds: inboxes.map((i) => i.id).toList(),
    );
    if (isClosed) return;

    emit(
      state.copyWith(
        inboxes: inboxes,
        labels: labels,
        teams: teams,
        agents: agentsRes.getOrElse(() => []),
        lifecycleStages: stages,
      ),
    );
  }

  Future<void> loadFilterOptions() async {
    if (isClosed) return;
    await PerformanceService.traceAsync('load_filter_options', () async {
      if (state.inboxes.isEmpty) {
        emit(state.copyWith(isLoadingFilters: true));
      }
      final res = await repo.fetchFilterOptions();
      if (isClosed) return;
      res.fold(
        (_) {
          if (!isClosed) emit(state.copyWith(isLoadingFilters: false));
        },
        (options) {
          if (!isClosed) {
            emit(
              state.copyWith(
                filterOptions: options,
                isLoadingFilters: false,
                inboxes: options.inboxes.isNotEmpty
                    ? options.inboxes
                    : state.inboxes,
                teams: options.teams.isNotEmpty ? options.teams : state.teams,
                agents: options.agents.isNotEmpty
                    ? options.agents
                    : state.agents,
              ),
            );
          }
        },
      );
    });
  }

  // --- Conversations Loading & Pagination ---

  Future<void> loadConversations({bool refresh = true}) async {
    if (isClosed) return;
    final requestGeneration = _conversationRequests.begin();
    final requestState = state;
    final hasActiveFilter =
        state.selectedInboxId != null ||
        state.selectedTeamId != null ||
        state.selectedLabel != null ||
        state.selectedLifecycleStageId != null ||
        state.selectedAssigneeId != null ||
        state.selectedAssigneeAgentBotId != null ||
        state.status != 'all' ||
        state.assigneeType != 'all' ||
        state.sortBy != 'newest' ||
        state.unrepliedOnly;

    final hasExistingData = state.conversations.isNotEmpty;
    if (!hasExistingData && !hasActiveFilter) {
      final activeAcc =
          _realtimeHandler.activeAccountId ?? _storage.activeAccountId;
      if (activeAcc != null &&
          activeAcc > 0 &&
          repo is ConversationRepository) {
        try {
          final cached = await (repo as ConversationRepository)
              .getCachedConversations(activeAcc);
          if (_conversationRequests.isCurrent(requestGeneration) &&
              cached.isNotEmpty &&
              state.conversations.isEmpty &&
              !isClosed) {
            emit(state.copyWith(conversations: cached, isLoading: false));
          }
        } catch (_) {}
      }
    }
    if (isClosed || !_conversationRequests.isCurrent(requestGeneration)) return;

    final hasDataNow = state.conversations.isNotEmpty;
    if (refresh && !hasDataNow) {
      emit(
        state.copyWith(
          conversations: [],
          isLoading: true,
          page: 1,
          hasMore: true,
          errorMessage: null,
        ),
      );
    } else {
      emit(state.copyWith(isLoading: true));
    }

    final totalStopwatch = Stopwatch()..start();
    final fetchStopwatch = Stopwatch()..start();

    await PerformanceService.traceAsync(
      'load_conversations',
      () async {
        final result = await repo.getConversations(
          status: requestState.status,
          assigneeType: requestState.assigneeType,
          inboxId: requestState.selectedInboxId,
          teamId: requestState.selectedTeamId,
          label: requestState.selectedLabel,
          assigneeId: requestState.selectedAssigneeId,
          assigneeAgentBotId: requestState.selectedAssigneeAgentBotId,
          lifecycleStageId: requestState.selectedLifecycleStageId,
          sortBy: requestState.apiSortBy,
          unrepliedOnly: requestState.unrepliedOnly,
          page: 1,
        );
        fetchStopwatch.stop();
        final serverDurationMs = fetchStopwatch.elapsedMilliseconds;

        if (isClosed || !_conversationRequests.isCurrent(requestGeneration))
          return;

        result.fold(
          (failure) {
            if (!isClosed)
              emit(
                state.copyWith(isLoading: false, errorMessage: failure.message),
              );
          },
          (list) {
            if (!isClosed) {
              renderStopwatch.reset();
              renderStopwatch.start();
              emit(
                state.copyWith(
                  conversations: list,
                  isLoading: false,
                  errorMessage: null,
                  page: 1,
                  hasMore: list.isNotEmpty,
                ),
              );
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (renderStopwatch.isRunning) {
                  renderStopwatch.stop();
                  totalStopwatch.stop();
                  final renderDurationMs = renderStopwatch.elapsedMilliseconds;
                  final totalDurationMs = totalStopwatch.elapsedMilliseconds;
                  debugPrint(
                    '════════════════════════════════════════════════════════\n'
                    '📊 [PERF METRICS] فلتر المحادثات (Status: ${state.status} | Assignee: ${state.assigneeType}):\n'
                    '   🌐 وقت استجابة السيرفر والشبكة: ${serverDurationMs}ms\n'
                    '   🎨 وقت رسم الواجهة وظهورها على الشاشة: ${renderDurationMs}ms\n'
                    '   ⏱️ إجمالي الوقت من لحظة الضغط حتى الظهور الفعلي: ${totalDurationMs}ms\n'
                    '════════════════════════════════════════════════════════',
                  );
                }
              });
              _prefetchTopConversations(list);
            }
          },
        );
      },
      attributes: {
        'status': requestState.status,
        'assignee_type': requestState.assigneeType,
        'refresh': refresh.toString(),
      },
      onResult: (trace, _) {
        trace.setMetric('conversation_count', state.conversations.length);
      },
    );
  }

  void _prefetchTopConversations(List<Conversation> list) {
    if (repo is! ConversationRepository) return;
    for (final c in list.take(3)) {
      if (repo.getCachedMessages(c.id) == null) {
        repo.getMessages(c.id);
      }
    }
  }

  Future<void> loadMoreConversations() async {
    if (!state.hasMore || state.isLoadingMore || state.isLoading || isClosed)
      return;

    final requestGeneration = _conversationRequests.begin();
    final requestState = state;
    emit(state.copyWith(isLoadingMore: true));
    final nextPage = requestState.page + 1;

    await PerformanceService.traceAsync(
      'load_more_conversations',
      () async {
        final result = await repo.getConversations(
          status: requestState.status,
          assigneeType: requestState.assigneeType,
          inboxId: requestState.selectedInboxId,
          teamId: requestState.selectedTeamId,
          label: requestState.selectedLabel,
          assigneeId: requestState.selectedAssigneeId,
          assigneeAgentBotId: requestState.selectedAssigneeAgentBotId,
          lifecycleStageId: requestState.selectedLifecycleStageId,
          sortBy: requestState.apiSortBy,
          unrepliedOnly: requestState.unrepliedOnly,
          page: nextPage,
        );

        if (isClosed || !_conversationRequests.isCurrent(requestGeneration))
          return;

        result.fold((failure) => emit(state.copyWith(isLoadingMore: false)), (
          list,
        ) {
          if (list.isEmpty) {
            emit(state.copyWith(isLoadingMore: false, hasMore: false));
            return;
          }

          final existingIds = state.conversations.map((c) => c.id).toSet();
          final newItems = list
              .where((c) => !existingIds.contains(c.id))
              .toList();

          if (newItems.isEmpty) {
            emit(
              state.copyWith(
                isLoadingMore: false,
                page: nextPage,
                hasMore: state.unrepliedOnly && list.isNotEmpty,
              ),
            );
            return;
          }

          emit(
            state.copyWith(
              conversations: [...state.conversations, ...newItems],
              isLoadingMore: false,
              page: nextPage,
              hasMore: state.unrepliedOnly
                  ? list.isNotEmpty
                  : list.length >= 15,
            ),
          );
        });
      },
      attributes: {'page': nextPage.toString()},
      onResult: (trace, _) {
        trace.setMetric('loaded_count', state.conversations.length);
      },
    );
  }

  // --- Workspace & Cache Lifecycle ---

  void reset() {
    _conversationRequests.invalidate();
    repo.clearCache();
    emit(const ConversationState());
  }

  int? _switchingAccountId;

  Future<void> onWorkspaceSwitched(int newAccountId) async {
    await _initializationFuture;
    if (_initializedWorkspaceId == newAccountId &&
        _realtimeHandler.activeAccountId == newAccountId) {
      return;
    }
    if (_switchingAccountId == newAccountId) return;
    if (_realtimeHandler.activeAccountId == newAccountId &&
        state.conversations.isNotEmpty) {
      return;
    }
    _switchingAccountId = newAccountId;
    try {
      await PerformanceService.traceAsync('workspace_switch', () async {
        _realtimeHandler.activeAccountId = newAccountId;
        repo.clearCache();

        emit(
          state.copyWith(
            conversations: const [],
            inboxes: const [],
            labels: const [],
            teams: const [],
            agents: const [],
            lifecycleStages: const [],
            page: 1,
            hasMore: true,
            isLoading: true,
            isLoadingFilters: true,
            errorMessage: null,
            status: 'all',
            assigneeType: 'all',
            clearInbox: true,
            clearTeam: true,
            clearLabel: true,
            clearStage: true,
            clearAssignee: true,
            clearAgentBot: true,
            filterOptions: const ConversationFilterOptions(),
          ),
        );

        await Future.wait([
          loadAuxiliaryData(),
          loadFilterOptions(),
          loadConversations(refresh: true),
        ]);
      }, attributes: {'account_id': newAccountId.toString()});
    } finally {
      if (_switchingAccountId == newAccountId) {
        _switchingAccountId = null;
      }
    }
  }

  // --- Filters Management ---

  void selectDrawerFilter({
    required String assigneeType,
    int? inboxId,
    String? label,
    int? stageId,
  }) {
    emit(
      state.copyWith(
        assigneeType: assigneeType,
        selectedInboxId: inboxId,
        clearInbox: inboxId == null,
        selectedLabel: label,
        clearLabel: label == null,
        selectedLifecycleStageId: stageId,
        clearStage: stageId == null,
        clearAssignee: true,
        clearAgentBot: true,
        conversations: const [],
        isLoading: true,
        page: 1,
        hasMore: true,
      ),
    );
    loadConversations(refresh: true);
  }

  void setStatus(String status) {
    if (state.status == status) return;
    emit(state.copyWith(status: status, isLoading: true, page: 1));
    loadConversations();
  }

  void setSortBy(String sortBy) {
    final normalized = sortBy == 'oldest' ? 'oldest' : 'newest';
    if (state.sortBy == normalized) return;
    emit(
      state.copyWith(
        sortBy: normalized,
        conversations: const [],
        isLoading: true,
        page: 1,
        hasMore: true,
      ),
    );
    loadConversations(refresh: true);
  }

  void setUnrepliedOnly(bool unrepliedOnly) {
    if (state.unrepliedOnly == unrepliedOnly) return;
    emit(
      state.copyWith(
        unrepliedOnly: unrepliedOnly,
        conversations: const [],
        isLoading: true,
        page: 1,
        hasMore: true,
      ),
    );
    loadConversations(refresh: true);
  }

  void setAssigneeType(String type) {
    if (state.assigneeType == type &&
        state.selectedAssigneeId == null &&
        state.selectedAssigneeAgentBotId == null)
      return;
    emit(
      state.copyWith(
        assigneeType: type,
        clearAssignee: true,
        clearAgentBot: true,
        isLoading: true,
        page: 1,
      ),
    );
    loadConversations();
  }

  void setAssigneeFilter(int? agentId) {
    if (state.selectedAssigneeId == agentId) return;
    emit(
      state.copyWith(
        selectedAssigneeId: agentId,
        clearAssignee: agentId == null,
        clearAgentBot: true,
        clearInbox: true,
        clearTeam: true,
        assigneeType: 'all',
        isLoading: true,
        page: 1,
      ),
    );
    loadConversations();
  }

  void setAiAgentFilter(int? agentBotId) {
    if (state.selectedAssigneeAgentBotId == agentBotId) return;
    emit(
      state.copyWith(
        selectedAssigneeAgentBotId: agentBotId,
        clearAgentBot: agentBotId == null,
        clearAssignee: true,
        clearInbox: true,
        clearTeam: true,
        assigneeType: 'all',
        isLoading: true,
        page: 1,
      ),
    );
    loadConversations();
  }

  void setInboxFilter(int? inboxId) {
    if (state.selectedInboxId == inboxId) return;
    emit(
      state.copyWith(
        selectedInboxId: inboxId,
        clearInbox: inboxId == null,
        clearAssignee: true,
        clearAgentBot: true,
        clearTeam: true,
        assigneeType: 'all',
        isLoading: true,
        page: 1,
      ),
    );
    loadConversations();
  }

  void setTeamFilter(int? teamId) {
    if (state.selectedTeamId == teamId) return;
    emit(
      state.copyWith(
        selectedTeamId: teamId,
        clearTeam: teamId == null,
        clearAssignee: true,
        clearAgentBot: true,
        clearInbox: true,
        assigneeType: 'all',
        page: 1,
      ),
    );
    loadConversations();
  }

  void clearAllFilters() {
    emit(
      state.copyWith(
        clearInbox: true,
        clearTeam: true,
        clearLabel: true,
        clearStage: true,
        clearAssignee: true,
        clearAgentBot: true,
        assigneeType: 'all',
        page: 1,
      ),
    );
    loadConversations();
  }

  void setLabelFilter(String? label) {
    if (state.selectedLabel == label) return;
    emit(
      state.copyWith(
        selectedLabel: label,
        clearLabel: label == null,
        assigneeType: 'all',
        clearInbox: true,
        clearTeam: true,
        clearStage: true,
        clearAssignee: true,
        clearAgentBot: true,
        conversations: const [],
        isLoading: true,
        page: 1,
        hasMore: true,
      ),
    );
    loadConversations(refresh: true);
  }

  void setLifecycleStageFilter(int? stageId) {
    if (state.selectedLifecycleStageId == stageId) return;
    emit(
      state.copyWith(
        selectedLifecycleStageId: stageId,
        clearStage: stageId == null,
        assigneeType: 'all',
        clearInbox: true,
        clearTeam: true,
        clearLabel: true,
        clearAssignee: true,
        clearAgentBot: true,
        conversations: const [],
        isLoading: true,
        page: 1,
        hasMore: true,
      ),
    );
    loadConversations(refresh: true);
  }

  /// Sorted and filtered conversations based on active filters and pinned status.
  List<Conversation> get filteredConversations {
    return ConversationFilterHelper.applyFiltersAndSorting(
      state.conversations,
      selectedLifecycleStageId: state.selectedLifecycleStageId,
      isAllTab: state.assigneeType == 'all',
    );
  }

  // --- Conversation Actions ---

  Future<Either<Failure, void>> togglePinConversation(
    int conversationId,
  ) async {
    final index = state.conversations.indexWhere((c) => c.id == conversationId);
    if (index == -1) return const Right(null);
    final isCurrentlyPinned = state.conversations[index].isPinned;

    final updatedList = List<Conversation>.from(state.conversations);
    updatedList[index] = updatedList[index].copyWith(
      isPinned: !isCurrentlyPinned,
    );
    emit(state.copyWith(conversations: updatedList));

    final res = isCurrentlyPinned
        ? await repo.unpinConversation(conversationId)
        : await repo.pinConversation(conversationId);

    res.fold((failure) {
      final rollbackList = List<Conversation>.from(state.conversations);
      final rIndex = rollbackList.indexWhere((c) => c.id == conversationId);
      if (rIndex != -1) {
        rollbackList[rIndex] = rollbackList[rIndex].copyWith(
          isPinned: isCurrentlyPinned,
        );
        emit(state.copyWith(conversations: rollbackList));
      }
    }, (_) {});
    return res;
  }

  void updateContactLifecycleStage(
    int contactId,
    String stageName, {
    int? conversationId,
  }) {
    final parsedStage = LifecycleStage.fromString(stageName);
    final updatedList = state.conversations.map((c) {
      if (c.contact.id == contactId ||
          (conversationId != null && c.id == conversationId)) {
        final updatedContact = c.contact.copyWith(
          lifecycleStage: parsedStage,
          customAttributes: {
            ...c.contact.customAttributes,
            'lifecycle_stage': stageName,
            'lead_status': stageName,
          },
        );
        return c.copyWith(
          contact: updatedContact,
          lifecycleStage: parsedStage,
          customAttributes: {
            ...c.customAttributes,
            'lifecycle_stage': stageName,
            'lead_status': stageName,
          },
        );
      }
      return c;
    }).toList();

    emit(state.copyWith(conversations: updatedList));
  }

  Future<Either<Failure, void>> toggleConversationStatus(
    int conversationId,
    String status,
  ) async {
    final res = await repo.toggleStatus(conversationId, status);
    res.fold((_) {}, (_) {
      loadConversations();
    });
    return res;
  }

  Future<void> muteConversation(int conversationId) async {
    await repo.muteConversation(conversationId);
    loadConversations();
  }

  Future<void> unmuteConversation(int conversationId) async {
    await repo.unmuteConversation(conversationId);
    loadConversations();
  }

  Future<Either<Failure, List<Conversation>>> searchConversations(
    String query,
  ) async {
    return await repo.searchConversations(query);
  }

  Future<Either<Failure, Conversation>> getConversation(int id) async {
    return await repo.getConversation(id);
  }

  Future<Either<Failure, List<Map<String, dynamic>>>> getPhoneDestinations({
    String? phoneNumber,
  }) async {
    return await repo.getPhoneDestinations(phoneNumber: phoneNumber);
  }

  Future<Either<Failure, Conversation>> startDirectChat({
    required String phoneNumber,
    required int inboxId,
    String? sourceId,
    String? contactName,
  }) async {
    final res = await repo.startDirectChat(
      phoneNumber: phoneNumber,
      inboxId: inboxId,
      sourceId: sourceId ?? phoneNumber,
      contactName: contactName,
    );
    res.fold((_) {}, (_) {
      loadConversations(refresh: true);
    });
    return res;
  }

  @override
  Future<void> close() {
    _batchFlushTimer?.cancel();
    _pendingConvUpdates.clear();
    _pendingMoveToTopIds.clear();
    _realtimeHandler.dispose();
    return super.close();
  }
}
