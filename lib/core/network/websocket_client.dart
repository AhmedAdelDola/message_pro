import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';
import '../config/app_config.dart';
import '../storage/secure_storage_service.dart';
import '../utils/sanitize_utf16.dart';

class RealtimeEvent {
  final String event;
  final Map<String, dynamic> data;

  RealtimeEvent({required this.event, required this.data});
}

class ActionCableClient {
  static final ActionCableClient _instance = ActionCableClient._internal();
  factory ActionCableClient() => _instance;
  ActionCableClient._internal()
    : _storage = SecureStorageService(),
      _channelFactory = WebSocketChannel.connect;

  @visibleForTesting
  // ignore: prefer_initializing_formals
  ActionCableClient.forTesting({
    required WebSocketChannel Function(Uri uri) channelFactory,
  }) : _storage = SecureStorageService(),
       _channelFactory = channelFactory;

  static const Duration _pingTimeout = Duration(seconds: 25);
  static const Duration _watchdogInterval = Duration(seconds: 10);

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _channelSubscription;
  Timer? _presenceTimer;
  Timer? _reconnectTimer;
  Timer? _watchdogTimer;
  Timer? _subscriptionTimer;

  bool _isConnected = false;
  bool _isConnecting = false;
  bool _wasConnectedBefore = false;
  bool _manualDisconnect = false;
  int _reconnectAttempts = 0;
  int _connectionEpoch = 0;
  DateTime? _lastServerActivityAt;
  DateTime? _connectingStartedAt;

  String? _lastPubSubToken;
  int? _lastAccountId;
  int? _lastUserId;
  String? _lastCustomWsUrl;

  final _eventController = StreamController<RealtimeEvent>.broadcast();
  Stream<RealtimeEvent> get events => _eventController.stream;

  final _reconnectedController = StreamController<void>.broadcast();

  /// Fires whenever the WebSocket successfully reconnects and confirms
  /// RoomChannel subscription after a previous connection.
  Stream<void> get onReconnected => _reconnectedController.stream;

  final _connectionStateController = StreamController<bool>.broadcast();
  Stream<bool> get isConnectedStream => _connectionStateController.stream;

  bool get isConnected => _isConnected;
  bool get isConnecting => _isConnecting;

  final SecureStorageService _storage;
  final WebSocketChannel Function(Uri uri) _channelFactory;

  Future<void> connect({
    required String pubSubToken,
    required int accountId,
    required int userId,
    String? customWsUrl,
  }) async {
    final credentialsChanged =
        _lastPubSubToken != pubSubToken ||
        _lastAccountId != accountId ||
        _lastUserId != userId ||
        _lastCustomWsUrl != customWsUrl;

    if ((_isConnecting || _isConnected) && !credentialsChanged) {
      return;
    }

    if (credentialsChanged) {
      final identityChanged =
          _lastAccountId != accountId || _lastUserId != userId;
      _cleanupChannel();
      _isConnected = false;
      _isConnecting = false;
      _reconnectTimer?.cancel();
      _reconnectAttempts = 0;
      if (identityChanged) {
        _wasConnectedBefore = false;
      }
    }

    _lastPubSubToken = pubSubToken;
    _lastAccountId = accountId;
    _lastUserId = userId;
    _lastCustomWsUrl = customWsUrl;
    _manualDisconnect = false;
    _isConnecting = true;
    _connectingStartedAt = DateTime.now();

    final epoch = ++_connectionEpoch;

    try {
      String wsUrl = customWsUrl ?? AppConfig.defaultWebSocketUrl;
      final savedBase = customWsUrl == null ? await _storage.getBaseUrl() : '';
      if (customWsUrl == null && savedBase.isNotEmpty) {
        final host = savedBase
            .replaceFirst(RegExp(r'^https?:\/\/'), '')
            .replaceAll(RegExp(r'\/+$'), '');
        final scheme = savedBase.startsWith('http://') ? 'ws://' : 'wss://';
        wsUrl = '$scheme$host/cable';
      }

      if (_manualDisconnect || epoch != _connectionEpoch) {
        _isConnecting = false;
        return;
      }

      debugPrint(
        'Connecting to WebSocket: $wsUrl (attempt: $_reconnectAttempts)',
      );
      final channel = _channelFactory(Uri.parse(wsUrl));
      _channel = channel;

      // The transport handshake is only the first step. The client is not
      // online until ActionCable confirms its RoomChannel subscription.
      await channel.ready.timeout(const Duration(seconds: 10));

      if (_manualDisconnect ||
          epoch != _connectionEpoch ||
          _channel != channel) {
        try {
          channel.sink.close();
        } catch (_) {}
        return;
      }

      _lastServerActivityAt = DateTime.now();
      _channelSubscription = channel.stream.listen(
        (dynamic rawMessage) {
          if (epoch != _connectionEpoch) return;
          _lastServerActivityAt = DateTime.now();
          _handleMessage(rawMessage, epoch);
        },
        onDone: () {
          if (epoch != _connectionEpoch || _manualDisconnect) return;
          debugPrint('WebSocket stream closed (onDone)');
          _handleDisconnect();
        },
        onError: (error) {
          if (epoch != _connectionEpoch || _manualDisconnect) return;
          debugPrint('WebSocket error: $error');
          _handleDisconnect();
        },
        cancelOnError: true,
      );

      _subscribe(pubSubToken, accountId, userId);
      _subscriptionTimer?.cancel();
      _subscriptionTimer = Timer(const Duration(seconds: 10), () {
        if (epoch == _connectionEpoch && !_isConnected) {
          debugPrint('ActionCable subscription confirmation timed out');
          _handleDisconnect();
        }
      });
    } catch (e) {
      if (epoch != _connectionEpoch || _manualDisconnect) return;
      debugPrint('WebSocket connection failed: $e');
      _handleDisconnect();
    }
  }

  void _subscribe(String token, int accountId, int userId) {
    if (_channel == null || !_isConnecting) return;

    final identifier = jsonEncode({
      'channel': 'RoomChannel',
      'pubsub_token': token,
      'account_id': accountId,
      'user_id': userId,
    });

    final payload = jsonEncode({
      'command': 'subscribe',
      'identifier': identifier,
    });

    try {
      _channel!.sink.add(payload);
    } catch (e) {
      debugPrint('Error subscribing to RoomChannel: $e');
    }
  }

  void _startPresenceTimer(String token, int accountId, int userId, int epoch) {
    _presenceTimer?.cancel();
    _presenceTimer = Timer.periodic(const Duration(seconds: 25), (_) {
      if (epoch != _connectionEpoch || !_isConnected || _channel == null) {
        return;
      }
      final identifier = jsonEncode({
        'channel': 'RoomChannel',
        'pubsub_token': token,
        'account_id': accountId,
        'user_id': userId,
      });

      final payload = jsonEncode({
        'command': 'message',
        'identifier': identifier,
        'data': jsonEncode({'action': 'update_presence'}),
      });

      try {
        _channel!.sink.add(payload);
      } catch (_) {
        _handleDisconnect();
      }
    });
  }

  void _startWatchdogTimer(int epoch) {
    _watchdogTimer?.cancel();
    _watchdogTimer = Timer.periodic(_watchdogInterval, (_) {
      if (epoch != _connectionEpoch || !_isConnected || _manualDisconnect) {
        return;
      }
      final last = _lastServerActivityAt;
      if (last != null && DateTime.now().difference(last) > _pingTimeout) {
        debugPrint(
          'WebSocket stale (no server ping for >${_pingTimeout.inSeconds}s), reconnecting...',
        );
        _handleDisconnect();
      }
    });
  }

  void _handleMessage(dynamic raw, int epoch) {
    if (epoch != _connectionEpoch || _manualDisconnect) return;
    try {
      final decoded = sanitizeJsonStrings(jsonDecode(raw.toString()));
      if (decoded is! Map<String, dynamic>) return;

      final type = decoded['type'];
      if (type == 'ping' || type == 'welcome') return;

      if (type == 'confirm_subscription') {
        if (_isConnected) return;
        debugPrint('ActionCable RoomChannel subscription confirmed!');
        _subscriptionTimer?.cancel();
        _subscriptionTimer = null;
        _isConnecting = false;
        _isConnected = true;
        _reconnectAttempts = 0;
        _connectionStateController.add(true);
        final token = _lastPubSubToken;
        final accountId = _lastAccountId;
        final userId = _lastUserId;
        if (token != null && accountId != null && userId != null) {
          _startPresenceTimer(token, accountId, userId, epoch);
          _startWatchdogTimer(epoch);
        }
        if (_wasConnectedBefore) {
          debugPrint(
            'WebSocket reconnected & subscribed! Emitting onReconnected',
          );
          _reconnectedController.add(null);
        }
        _wasConnectedBefore = true;
        return;
      }

      if (type == 'disconnect') {
        debugPrint(
          'ActionCable server requested disconnect: ${decoded['reason']}',
        );
        _handleDisconnect();
        return;
      }

      final message = decoded['message'];
      if (message is Map<String, dynamic>) {
        final event = message['event'];
        final data = message['data'];
        if (event is String && data is Map<String, dynamic>) {
          _eventController.add(RealtimeEvent(event: event, data: data));
        }
      }
    } catch (e) {
      debugPrint('Error parsing ActionCable message: $e');
    }
  }

  void _cleanupChannel() {
    _subscriptionTimer?.cancel();
    _subscriptionTimer = null;
    _presenceTimer?.cancel();
    _presenceTimer = null;
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    final sub = _channelSubscription;
    _channelSubscription = null;
    sub?.cancel();
    final ch = _channel;
    _channel = null;
    try {
      ch?.sink.close();
    } catch (_) {}
  }

  void _handleDisconnect() {
    _connectionEpoch++;
    _cleanupChannel();

    final wasConnectedOrConnecting = _isConnected || _isConnecting;
    _isConnected = false;
    _isConnecting = false;
    if (wasConnectedOrConnecting) {
      _connectionStateController.add(false);
    }

    if (_manualDisconnect ||
        _lastPubSubToken == null ||
        _lastAccountId == null ||
        _lastUserId == null) {
      return;
    }

    _reconnectAttempts++;
    final delaySeconds = min(
      20,
      max(2, pow(2, min(_reconnectAttempts, 4)).toInt()),
    );
    debugPrint(
      'WebSocket disconnected. Reconnecting in $delaySeconds seconds (attempt $_reconnectAttempts)...',
    );

    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: delaySeconds), () {
      if (!_manualDisconnect &&
          !_isConnected &&
          !_isConnecting &&
          _lastPubSubToken != null) {
        connect(
          pubSubToken: _lastPubSubToken!,
          accountId: _lastAccountId!,
          userId: _lastUserId!,
          customWsUrl: _lastCustomWsUrl,
        );
      }
    });
  }

  /// Ensures the socket is alive after app resume or network switch.
  Future<void> ensureConnected() async {
    if (_manualDisconnect ||
        _lastPubSubToken == null ||
        _lastAccountId == null ||
        _lastUserId == null) {
      return;
    }
    if (_isConnecting) {
      final started = _connectingStartedAt;
      if (started == null ||
          DateTime.now().difference(started) < const Duration(seconds: 12)) {
        return;
      }
      // Stuck handshake: fall through and reset the connection.
    }

    final last = _lastServerActivityAt;
    final isStale =
        !_isConnected ||
        last == null ||
        DateTime.now().difference(last) > const Duration(seconds: 15);

    if (isStale) {
      _reconnectTimer?.cancel();
      _reconnectAttempts = 0;
      _connectionEpoch++;
      _cleanupChannel();
      _isConnected = false;
      _isConnecting = false;
      await connect(
        pubSubToken: _lastPubSubToken!,
        accountId: _lastAccountId!,
        userId: _lastUserId!,
        customWsUrl: _lastCustomWsUrl,
      );
    }
  }

  /// Manually force a reconnect and refresh.
  Future<void> refreshConnection() async {
    final token = _lastPubSubToken;
    final accId = _lastAccountId;
    final uId = _lastUserId;
    final customUrl = _lastCustomWsUrl;
    disconnect();
    if (token != null && accId != null && uId != null) {
      await connect(
        pubSubToken: token,
        accountId: accId,
        userId: uId,
        customWsUrl: customUrl,
      );
    }
  }

  void disconnect({bool clearSession = false}) {
    _manualDisconnect = true;
    _connectionEpoch++;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cleanupChannel();
    _isConnected = false;
    _isConnecting = false;
    _connectionStateController.add(false);

    if (clearSession) {
      _lastPubSubToken = null;
      _lastAccountId = null;
      _lastUserId = null;
      _lastCustomWsUrl = null;
      _lastServerActivityAt = null;
      _wasConnectedBefore = false;
      _reconnectAttempts = 0;
    }
  }
}
