import 'package:flutter_test/flutter_test.dart';
import 'package:message_pro/core/network/auth_interceptor.dart';

void main() {
  group('AuthInterceptor account path resolution', () {
    test(
      'uses the request account override instead of a later active account',
      () {
        expect(
          AuthInterceptor.resolveAccountPath(
            'notification_subscriptions',
            accountId: 42,
          ),
          'api/v1/accounts/42/notification_subscriptions',
        );
      },
    );

    test(
      'keeps authentication and non-account routes outside account scope',
      () {
        expect(
          AuthInterceptor.resolveAccountPath(
            'auth/sign_in',
            accountId: 42,
            isAuthRoute: true,
          ),
          'auth/sign_in',
        );
        expect(
          AuthInterceptor.resolveAccountPath(
            'health',
            accountId: 42,
            isNonAccountRoute: true,
          ),
          'api/v1/health',
        );
      },
    );
  });
}
