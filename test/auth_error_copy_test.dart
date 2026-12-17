import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/auth/auth_error.dart';

void main() {
  group('AuthErrorCopy', () {
    const copy = AuthErrorCopy.tenantDefault();

    test('maps every AuthErrorCode to a non-empty friendly message', () {
      for (final code in AuthErrorCode.values) {
        final message = copy.messageFor(code);
        expect(message, isNotEmpty, reason: 'Missing copy for $code');
        expect(
          message,
          isNot(contains('firebase')),
          reason: 'Raw provider leak for $code',
        );
        expect(
          message,
          isNot(contains('Exception')),
          reason: 'Raw exception leak for $code',
        );
      }
    });

    test('wrongPassword returns friendly copy and never raw provider text', () {
      const exception = AuthException(
        AuthErrorCode.wrongPassword,
        rawMessage: '[firebase_auth/wrong-password] The password is invalid.',
      );
      final message = copy.messageForException(exception);
      expect(message, contains('password'));
      expect(message, isNot(contains('firebase_auth')));
    });
  });
}
