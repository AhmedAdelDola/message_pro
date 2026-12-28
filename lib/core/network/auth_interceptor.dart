import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import '../config/app_config.dart';
import '../storage/secure_storage_service.dart';

class AuthInterceptor extends Interceptor {
  final SecureStorageService _storage;
  static const _authSeqKey = '_auth_seq';
  int _requestSequence = 0;
  int _latestAppliedSequence = 0;
  Future<void> _writeChain = Future<void>.value();

  final Future<void> Function()? checkProfile;
  final VoidCallback? onSessionExpired;
  Future<void>? _checking;
  int _epoch = 0;
  static const _epochKey = '_auth_epoch';

  AuthInterceptor({
    SecureStorageService? storage,
    this.checkProfile,
    this.onSessionExpired,
  }) : _storage = storage ?? SecureStorageService();

  @visibleForTesting
  int get latestAppliedSequence => _latestAppliedSequence;

  @visibleForTesting
  Future<void> applyAuthResponseForTesting({
    required int sequence,
    required String accessToken,
    required String client,
    required String uid,
  }) => _enqueueCredentialWrite(
    sequence: sequence,
    accessToken: accessToken,
    client: client,
    uid: uid,
  );

  Future<void> _enqueueCredentialWrite({
    required int sequence,
    required String accessToken,
    required String client,
    required String uid,
    int? epoch,
  }) {
    _writeChain = _writeChain.then((_) async {
      if (epoch != null && epoch != _epoch) return;
      if (sequence < _latestAppliedSequence) return;
      try {
        await _storage.saveAuthCredentials(
          accessToken: accessToken,
          client: client,
          uid: uid,
        );
        _latestAppliedSequence = sequence;
      } catch (_) {
        // Keep the last successfully stored sequence so an older successful
        // response can still be applied if this write failed.
      }
    });
    return _writeChain;
  }

  @visibleForTesting
  static String resolveAccountPath(
    String path, {
    int? accountId,
    bool isAuthRoute = false,
    bool isNonAccountRoute = false,
  }) {
    if (path.startsWith('http://') || path.startsWith('https://')) return path;
    if (path.startsWith('api/v1/') ||
        path.startsWith('api/v2/') ||
        isAuthRoute) {
      return path;
    }
    if (isNonAccountRoute) return 'api/v1/$path';
    if (accountId != null && accountId > 0) {
      return 'api/v1/accounts/$accountId/$path';
    }
    return 'api/v1/$path';
  }

  @override
  void onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    options.extra[_authSeqKey] = ++_requestSequence;
    options.extra[_epochKey] = _epoch;
    // 1. Add device headers
    options.headers['X-Chatwoot-Client-Name'] = AppConfig.clientName;
    options.headers['X-Chatwoot-Client-Version'] = AppConfig.appVersion;
    options.headers['User-Agent'] =
        '${AppConfig.clientName}/${AppConfig.appVersion} (mobile)';

    // 2. Add auth tokens if available
    final authHeaders = await _storage.getAuthHeaders();
    if (options.extra.containsKey('sim_agent') &&
        (authHeaders == null ||
            options.uri.origin != 'https://omni.message-pro.com' ||
            await _storage.getActiveAccountId() !=
                options.extra['sim_account'] ||
            (await _storage.getUserData())?['id'] !=
                options.extra['sim_agent'])) {
      handler.reject(
        DioException(requestOptions: options, type: DioExceptionType.cancel),
      );
      return;
    }
    if (authHeaders != null && _sameServer(options)) {
      options.headers['access-token'] = authHeaders['access-token'];
      options.headers['client'] = authHeaders['client'];
      options.headers['uid'] = authHeaders['uid'];
    }

    // 3. Resolve path with account_id if needed
    final rawPath = options.path;
    final isAuth =
        AppConfig.authRoutes.any((r) => rawPath.startsWith(r)) ||
        rawPath.startsWith('auth/');
    final isNonAccount = AppConfig.nonAccountRoutes.any(
      (r) => rawPath.startsWith(r),
    );

    if (!rawPath.startsWith('http://') && !rawPath.startsWith('https://')) {
      int? accountId = options.extra['account_id_override'] as int?;
      if (!isAuth && !isNonAccount && accountId == null) {
        accountId = await _storage.getActiveAccountId();
        if (accountId == null || accountId <= 0) {
          final userData = await _storage.getUserData();
          final userAcc =
              userData?['account_id'] ?? userData?['current_account_id'];
          if (userAcc is int && userAcc > 0) {
            accountId = userAcc;
            await _storage.saveActiveAccountId(userAcc);
          }
        }
      }
      options.path = resolveAccountPath(
        rawPath,
        accountId: accountId,
        isAuthRoute: isAuth,
        isNonAccountRoute: isNonAccount,
      );
    }

    handler.next(options);
  }

  @override
  void onResponse(Response response, ResponseInterceptorHandler handler) async {
    final request = response.requestOptions;
    if (!_sameServer(request) || request.extra[_epochKey] != _epoch) {
      handler.next(response);
      return;
    }
    if (response.statusCode == 401) {
      await _handleUnauthorized(request);
      handler.next(response);
      return;
    }
    // Google login validates the full response before persisting a new session.
    if (request.uri.path == '/api/v1/auth/google') {
      handler.next(response);
      return;
    }
    // Rotate tokens from Devise Token Auth response headers safely under concurrent requests
    final newAccessToken = response.headers.value('access-token');
    final newClient = response.headers.value('client');
    final newUid = response.headers.value('uid');
    final seq = response.requestOptions.extra[_authSeqKey] as int? ?? 0;

    if (response.requestOptions.extra.containsKey('sim_agent') &&
        (await _storage.getUserData())?['id'] !=
            response.requestOptions.extra['sim_agent']) {
      handler.next(response);
      return;
    }
    if (newAccessToken != null &&
        newClient != null &&
        newUid != null &&
        newAccessToken.isNotEmpty &&
        seq >= _latestAppliedSequence) {
      await _enqueueCredentialWrite(
        sequence: seq,
        epoch: request.extra[_epochKey] as int?,
        accessToken: newAccessToken,
        client: newClient,
        uid: newUid,
      );
    }

    handler.next(response);
  }

  bool _sameServer(RequestOptions request) {
    final base = Uri.tryParse(request.baseUrl);
    return base != null &&
        base.hasAuthority &&
        request.uri.hasAuthority &&
        base.origin == request.uri.origin;
  }

  Future<bool> _matchesSession(RequestOptions request) async {
    final credentials = await _storage.getAuthHeaders();
    return credentials != null &&
        request.extra[_epochKey] == _epoch &&
        ['access-token', 'uid', 'client'].every(
          (key) =>
              credentials[key]?.isNotEmpty == true &&
              credentials[key] == request.headers[key],
        );
  }

  Future<void> _handleUnauthorized(RequestOptions request) async {
    try {
      final path = request.uri.path;
      if (!_sameServer(request) ||
          !path.startsWith('/api/') ||
          path.startsWith('/api/v1/auth/') ||
          request.headers['access-token'] == null ||
          !await _matchesSession(request)) {
        return;
      }

      // Account endpoints also use 401 for permission denials. Only an
      // authenticated GET of our own profile can invalidate the session.
      if (request.method != 'GET' || path != '/api/v1/profile') {
        final verify = checkProfile;
        if (verify == null) return;
        await (_checking ??= verify().whenComplete(() => _checking = null));
        return;
      }
      // Serialize with token rotation, then re-check after earlier writes.
      _writeChain = _writeChain
          .then((_) async {
            if (!await _matchesSession(request)) return;
            _epoch++;
            try {
              await _storage.clearSession();
            } finally {
              onSessionExpired?.call();
            }
          })
          .catchError((Object _) {});
      await _writeChain;
    } catch (_) {
      // A failed probe (offline, timeout, etc.) is not proof of expiry.
    }
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) async {
    if (err.response?.statusCode == 401) {
      await _handleUnauthorized(err.requestOptions);
    }
    handler.next(err);
  }
}
