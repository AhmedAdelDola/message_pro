import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/network/auth_interceptor.dart';
import 'package:message_pro/core/storage/secure_storage_service.dart';

class _FakeSecureStorage implements SecureStorageService {
  final attemptedTokens = <String>[];
  String? persistedToken;
  String? tokenToFail;

  @override
  Future<void> saveAuthCredentials({
    required String accessToken,
    required String client,
    required String uid,
    String? pubSubToken,
  }) async {
    attemptedTokens.add(accessToken);
    if (accessToken == tokenToFail) {
      throw StateError('simulated secure storage failure');
    }
    persistedToken = accessToken;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  test(
    'late older token response cannot overwrite the latest response',
    () async {
      final storage = _FakeSecureStorage();
      final interceptor = AuthInterceptor(storage: storage);

      await interceptor.applyAuthResponseForTesting(
        sequence: 8,
        accessToken: 'new-token',
        client: 'new-client',
        uid: 'agent@example.com',
      );
      await interceptor.applyAuthResponseForTesting(
        sequence: 7,
        accessToken: 'stale-token',
        client: 'old-client',
        uid: 'agent@example.com',
      );

      expect(storage.attemptedTokens, ['new-token']);
      expect(storage.persistedToken, 'new-token');
      expect(interceptor.latestAppliedSequence, 8);
    },
  );

  test(
    'failed newest token write does not block an older successful write',
    () async {
      final storage = _FakeSecureStorage()..tokenToFail = 'new-token';
      final interceptor = AuthInterceptor(storage: storage);

      await interceptor.applyAuthResponseForTesting(
        sequence: 8,
        accessToken: 'new-token',
        client: 'new-client',
        uid: 'agent@example.com',
      );
      await interceptor.applyAuthResponseForTesting(
        sequence: 7,
        accessToken: 'older-successful-token',
        client: 'old-client',
        uid: 'agent@example.com',
      );

      expect(storage.attemptedTokens, ['new-token', 'older-successful-token']);
      expect(storage.persistedToken, 'older-successful-token');
      expect(interceptor.latestAppliedSequence, 7);
    },
  );
}
