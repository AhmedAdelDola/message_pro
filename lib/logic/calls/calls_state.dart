import '../../data/models/sim_call.dart';

class CallsState {
  final List<SimCall> calls;
  final Json stats;
  final CallAccess? access;
  final String? cursor, error;
  final bool loading;
  const CallsState({
    this.calls = const [],
    this.stats = const {},
    this.access,
    this.cursor,
    this.error,
    this.loading = false,
  });
}
