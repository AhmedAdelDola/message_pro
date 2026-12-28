import 'dart:async';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:dio/dio.dart';
import '../../data/models/sim_call.dart';
import '../../data/repositories/sim_calls_repository.dart';
import 'advanced_dialer.dart';
import 'sim_sync.dart';
import 'calls_state.dart';

/// Server-authoritative cubit for SIM call logs (Standard & Advanced).
/// Local storage is used strictly for the sync outbox, never merged into UI state.
class CallsCubit extends Cubit<CallsState> {
  final CallsGateway api;
  final WorkDialer dialer;
  final SimSync sync;
  final CallScope scope;
  final int? contact;

  CallsCubit(this.api, this.dialer, this.sync, this.scope, this.contact)
    : super(const CallsState(loading: true));

  int _generation = 0;
  Json filters = {};
  Timer? _timer;
  int _failures = 0;
  StreamSubscription<String>? _updates;

  void start() {
    _updates = SimSync.updates.where((key) => key == scope.key).listen((_) {
      if (!isClosed) unawaited(refresh());
    });
    refresh();
    _schedule();
  }

  void _schedule() {
    _timer?.cancel();
    if (isClosed) return;
    _timer = Timer(Duration(seconds: 4 << _failures.clamp(0, 4)), () async {
      try {
        if (state.access != null && contact == null) {
          if (await sync.flush()) await refresh();
        } else if (state.error != null) {
          await refresh();
          if (state.error != null) throw StateError('retry');
        }
        _failures = 0;
      } catch (_) {
        _failures++;
      }
      _schedule();
    });
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    _generation++;
    _updates?.cancel();
    return super.close();
  }

  Future<void> refresh({bool more = false}) async {
    if (isClosed) return;
    final gen = ++_generation;
    final previous = state;
    final query = <String, dynamic>{
      ...filters,
      if (contact != null) 'contact_id': contact,
    };
    query.removeWhere((_, v) => v == null || v == '');
    try {
      final caps = await api.authorizeCapabilities();
      final isReady = await dialer.ready();
      final standardReady = !isReady && dialer is AndroidDialer
          ? await (dialer as AndroidDialer).standardEnabled()
          : false;
      final access = CallAccess(
        caps.allowed,
        isReady,
        standardReady: standardReady,
        incomingEnabled: caps.incoming,
        modes: caps.modes,
      );
      if (isClosed || gen != _generation) return;

      // In Standard incoming mode, trigger a bounded call-log scan before syncing.
      if (contact == null &&
          access.supportsIncoming &&
          access.supportsStandard &&
          !isReady &&
          dialer is AndroidDialer) {
        try {
          await (dialer as AndroidDialer).scanIncomingLog();
        } catch (_) {
          /* Never block reading server history if local scan fails. */
        }
      }

      // Sync any completed outbox entries without merging them locally.
      if (contact == null) {
        try {
          await sync.flush();
        } on DioException {
          /* Reading still works if writes are restricted. */
        }
      }

      final page = await api.list(query, more ? previous.cursor : null);
      final totals = contact == null
          ? await api.stats(query)
          : <String, dynamic>{};
      if (isClosed || gen != _generation) return;

      List<SimCall> items;
      if (more) {
        final merged = <int, SimCall>{
          for (final c in previous.calls) c.id: c,
        };
        for (final c in page.items) {
          final prior = merged[c.id];
          merged[c.id] = prior != null && prior.version > c.version ? prior : c;
        }
        items = merged.values.toList();
      } else {
        // On full refresh, replace entirely so timeout/status updates with equal
        // version and removed records reflect the server immediately.
        final dedup = <int, SimCall>{};
        for (final c in page.items) {
          dedup[c.id] = c;
        }
        items = dedup.values.toList();
      }

      emit(
        CallsState(
          calls: items,
          stats: totals,
          access: access,
          cursor: page.cursor,
        ),
      );
    } catch (e) {
      if (!isClosed && gen == _generation) {
        final code = e is DioException ? e.response?.statusCode : null;
        emit(
          CallsState(
            error: e is StateError || code == 404 || code == 403
                ? null
                : 'تعذّر تحميل سجل المكالمات',
          ),
        );
      }
    }
  }

  Future<void> save(SimCall call, String note) async {
    await api.note(call, note.trim().isEmpty ? null : note.trim());
    await refresh();
  }
}
