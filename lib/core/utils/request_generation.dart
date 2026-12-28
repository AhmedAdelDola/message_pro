/// Identifies the newest request in a group and lets callers discard stale work.
class RequestGeneration {
  int _value = 0;

  int get current => _value;

  int begin() => ++_value;

  /// Invalidates all requests already in flight.
  void invalidate() => _value++;

  bool isCurrent(int generation) => generation == _value;
}
