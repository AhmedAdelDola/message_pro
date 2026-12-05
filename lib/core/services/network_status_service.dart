import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import '../config/app_config.dart';
import '../network/websocket_client.dart';
import '../storage/secure_storage_service.dart';

enum NetworkConnectionState { online, reconnecting, offline }

/// Monitors actual network reachability and ActionCable connection state.
/// Debounces brief reconnects so the banner never flickers during normal handshakes.
class NetworkStatusService {
  final ActionCableClient ws;
  final SecureStorageService storage;
  final Future<void> Function()? onReachable;

  final _controller = StreamController<NetworkConnectionState>.broadcast();
  Stream<NetworkConnectionState> get statusStream => _controller.stream;

  NetworkConnectionState _currentState = NetworkConnectionState.online;
  NetworkConnectionState get currentState => _currentState;

  StreamSubscription<bool>? _wsSub;
  Timer? _debounceTimer;
  Timer? _pollTimer;
  bool _started = false;
  bool _isChecking = false;
  bool _checkPending = false;

  NetworkStatusService({
    required this.ws,
    required this.storage,
    this.onReachable,
  });

  void start() {
    if (_started) return;
    _started = true;

    _wsSub = ws.isConnectedStream.listen((connected) {
      if (connected) {
        _debounceTimer?.cancel();
        _pollTimer?.cancel();
        _emitState(NetworkConnectionState.online);
      } else {
        _scheduleCheck();
      }
    });
  }

  /// Called by API interceptors when an HTTP request fails due to connectivity.
  void reportConnectionError() {
    if (!_started) return;
    _scheduleCheck(immediate: true);
  }

  void _scheduleCheck({bool immediate = false}) {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(
      immediate ? Duration.zero : const Duration(seconds: 2),
      () => _verifyReachability(),
    );
  }

  Future<void> _verifyReachability() async {
    await _runExclusiveCheck(() async {
      final reachable = await hasInternetAccess();
      if (!reachable) {
        _emitState(NetworkConnectionState.offline);
        _startRecoveryPolling();
      } else if (!ws.isConnected) {
        // Internet is up, socket is still reconnecting
        _emitState(NetworkConnectionState.reconnecting);
        _startRecoveryPolling();
      } else {
        _pollTimer?.cancel();
        _emitState(NetworkConnectionState.online);
      }
    });
  }

  Future<void> _runExclusiveCheck(Future<void> Function() check) async {
    if (_isChecking) {
      _checkPending = true;
      return;
    }
    _isChecking = true;
    try {
      await check();
    } finally {
      _isChecking = false;
      if (_checkPending) {
        _checkPending = false;
        unawaited(_verifyReachability());
      }
    }
  }

  void _startRecoveryPolling() {
    if (_pollTimer?.isActive == true) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      await _runExclusiveCheck(() async {
        final reachable = await hasInternetAccess();
        if (reachable) {
          await ws.ensureConnected();
          if (ws.isConnected) {
            _pollTimer?.cancel();
            _emitState(NetworkConnectionState.online);
          } else {
            _emitState(NetworkConnectionState.reconnecting);
          }
        } else {
          _emitState(NetworkConnectionState.offline);
        }
      });
    });
  }

  /// Lightweight DNS lookup against the configured backend host.
  @visibleForTesting
  Future<bool> hasInternetAccess() async {
    try {
      final base = await storage.getBaseUrl();
      final uri = Uri.tryParse(
        base.isNotEmpty ? base : AppConfig.defaultBaseUrl,
      );
      final host = (uri != null && uri.host.isNotEmpty)
          ? uri.host
          : 'omni.message-pro.com';
      final result = await InternetAddress.lookup(
        host,
      ).timeout(const Duration(seconds: 4));
      return result.isNotEmpty && result.first.rawAddress.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  void _emitState(NetworkConnectionState next) {
    if (_currentState == next) return;
    final recovered =
        next == NetworkConnectionState.online &&
        _currentState != NetworkConnectionState.online;
    _currentState = next;
    if (recovered && onReachable != null) unawaited(onReachable!());
    if (!_controller.isClosed) {
      _controller.add(next);
    }
  }

  void dispose() {
    _debounceTimer?.cancel();
    _pollTimer?.cancel();
    _wsSub?.cancel();
    _controller.close();
    _started = false;
  }
}
