import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:uuid/uuid.dart';
import '../../core/utils/request_generation.dart';
import '../../data/models/message_forward.dart';
import '../../data/repositories/message_forward_repository.dart';

enum ForwardPhase {
  loading,
  ready,
  loadingMore,
  loadFailed,
  sending,
  sendFailed,
  sent,
}

class ForwardState {
  final List<ForwardTarget> targets;
  final ForwardPhase phase;
  final ForwardTarget? selected;
  final ForwardFailure? failure;
  final bool hasMore;
  const ForwardState({
    this.targets = const [],
    this.phase = ForwardPhase.loading,
    this.selected,
    this.failure,
    this.hasMore = false,
  });

  bool get sending =>
      phase == ForwardPhase.sending || phase == ForwardPhase.sent;
  bool get loading =>
      phase == ForwardPhase.loading || phase == ForwardPhase.loadingMore;
  bool get canSend =>
      selected != null &&
      !sending &&
      !loading &&
      !(phase == ForwardPhase.sendFailed &&
          failure == ForwardFailure.unavailable);

  ForwardState transition(ForwardPhase phase, {ForwardFailure? failure}) =>
      ForwardState(
        phase: phase,
        targets: targets,
        selected: selected,
        hasMore: hasMore,
        failure: failure,
      );
}

class MessageForwardCubit extends Cubit<ForwardState> {
  final MessageForwardRepository _repository;
  final ForwardSource source;
  final _generation = RequestGeneration();
  // Retrying an ambiguous response must never create a second copy.
  final _requestIds = <int, String>{};
  Timer? _debounce;
  String _query = '';
  int _page = 0;

  MessageForwardCubit(this._repository, this.source)
    : super(const ForwardState());

  void search(String value) {
    if (state.sending || value.trim() == _query) return;
    _query = value.trim();
    _generation.invalidate();
    _debounce?.cancel();
    _page = 0;
    emit(const ForwardState());
    _debounce = Timer(const Duration(milliseconds: 300), load);
  }

  Future<void> load() async {
    if (isClosed ||
        state.sending ||
        (_page > 0 && (!state.hasMore || state.loading))) {
      return;
    }
    _debounce?.cancel();
    final generation = _generation.begin();
    var page = _page + 1;
    emit(
      state.transition(
        page == 1 ? ForwardPhase.loading : ForwardPhase.loadingMore,
      ),
    );
    try {
      // The server paginates all channels. Skip a bounded number of
      // QR-empty pages so a mixed workspace doesn't look empty.
      ForwardPage result;
      while (true) {
        result = await _repository.targets(source, _query, page);
        if (isClosed || !_generation.isCurrent(generation)) return;
        if (result.targets.isNotEmpty || !result.hasMore || page - _page >= 3) {
          break;
        }
        page++;
      }
      final merged = {
        for (final t in state.targets) t.id: t,
        for (final t in result.targets)
          if (t.id != source.conversationId) t.id: t,
      };
      _page = page;
      final selected = merged[state.selected?.id];
      emit(
        ForwardState(
          targets: List.unmodifiable(merged.values),
          selected: selected?.available == true ? selected : null,
          phase: ForwardPhase.ready,
          hasMore: result.hasMore,
        ),
      );
    } catch (e) {
      if (!isClosed && _generation.isCurrent(generation)) {
        emit(state.transition(ForwardPhase.loadFailed, failure: _failure(e)));
      }
    }
  }

  void select(ForwardTarget target) {
    if (state.sending ||
        state.loading ||
        !target.available ||
        !state.targets.contains(target)) {
      return;
    }
    emit(
      ForwardState(
        targets: state.targets,
        hasMore: state.hasMore,
        phase: ForwardPhase.ready,
        selected: state.selected == target ? null : target,
      ),
    );
  }

  Future<void> send() async {
    if (isClosed || !state.canSend) return;
    final target = state.selected!;
    final requestId = _requestIds.putIfAbsent(
      target.id,
      () => const Uuid().v4(),
    );
    emit(state.transition(ForwardPhase.sending));
    try {
      await _repository.forward(source, target.id, requestId);
      if (!isClosed) emit(state.transition(ForwardPhase.sent));
    } catch (e) {
      if (!isClosed) {
        emit(state.transition(ForwardPhase.sendFailed, failure: _failure(e)));
      }
    }
  }

  ForwardFailure _failure(Object e) =>
      e is ForwardFailure ? e : ForwardFailure.unexpected;

  @override
  Future<void> close() {
    _generation.invalidate();
    _debounce?.cancel();
    _repository.cancel();
    return super.close();
  }
}
