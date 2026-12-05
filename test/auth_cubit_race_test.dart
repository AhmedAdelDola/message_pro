import 'dart:async';

import 'package:dartz/dartz.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/error/failures.dart';
import 'package:message_pro/core/network/websocket_client.dart';
import 'package:message_pro/core/storage/secure_storage_service.dart';
import 'package:message_pro/data/models/user.dart';
import 'package:message_pro/data/repositories/auth_repository.dart';
import 'package:message_pro/logic/auth/auth_cubit.dart';
import 'package:message_pro/logic/auth/auth_state.dart';

class _DeferredAuthRepository implements IAuthRepository {
  final restoreCompleter = Completer<Either<Failure, User>>();

  @override
  Future<Either<Failure, User>> restoreSession() => restoreCompleter.future;

  @override
  Future<Either<Failure, void>> signOut() async => const Right(null);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _UnusedSecureStorage implements SecureStorageService {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'a pending session restore cannot re-authenticate after logout',
    () async {
      final repository = _DeferredAuthRepository();
      final cubit = AuthCubit(
        authRepo: repository,
        storage: _UnusedSecureStorage(),
        ws: ActionCableClient(),
      );
      addTearDown(cubit.close);

      final restore = cubit.restoreSession();
      await cubit.logout();
      repository.restoreCompleter.complete(
        Right(
          User.fromJson({
            'id': 12,
            'account_id': 5,
            'name': 'Test Agent',
            'email': 'agent@example.com',
            'accounts': [],
          }),
        ),
      );

      expect(await restore, isFalse);
      expect(cubit.state, isA<Unauthenticated>());
    },
  );
}
