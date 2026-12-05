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

  AuthInterceptor({SecureStorageService? storage})
    : _storage = storage ?? SecureStorageService();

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
  }) {
    _writeChain = _writeChain.then((_) async {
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
    // 1. Add device headers
    options.headers['X-Chatwoot-Client-Name'] = AppConfig.clientName;
    options.headers['X-Chatwoot-Client-Version'] = AppConfig.appVersion;
    options.headers['User-Agent'] =
        '${AppConfig.clientName}/${AppConfig.appVersion} (mobile)';

    // 2. Add auth tokens if available
    final authHeaders = await _storage.getAuthHeaders();
    if (authHeaders != null) {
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
    // Rotate tokens from Devise Token Auth response headers safely under concurrent requests
    final newAccessToken = response.headers.value('access-token');
    final newClient = response.headers.value('client');
    final newUid = response.headers.value('uid');
    final seq = response.requestOptions.extra[_authSeqKey] as int? ?? 0;

    if (newAccessToken != null &&
        newClient != null &&
        newUid != null &&
        newAccessToken.isNotEmpty &&
        seq >= _latestAppliedSequence) {
      await _enqueueCredentialWrite(
        sequence: seq,
        accessToken: newAccessToken,
        client: newClient,
        uid: newUid,
      );
    }

    handler.next(response);
  }

  @override
  void onError(DioException err, ErrorInterceptorHandler handler) {
    if (err.response?.statusCode == 401) {
      // Token expired or invalid
    }
    handler.next(err);
  }
}
