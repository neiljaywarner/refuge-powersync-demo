import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/auth/auth_error.dart';
import 'package:refuge_powersync_demo/src/auth/auth_session.dart';

void main() {
  group('FakeAuthGateway', () {
    test('signInWithEmail succeeds for valid credentials', () async {
      final gateway = FakeAuthGateway();
      final session = await gateway.signInWithEmail(
        'member@example.com',
        'correct-password',
      );
      expect(session.status, AuthStatus.signedInVerified);
      expect(session.email, 'member@example.com');
    });

    test('signInWithEmail throws AuthException on wrong password', () async {
      final gateway = FakeAuthGateway();
      expect(
        () => gateway.signInWithEmail('member@example.com', 'wrong-password'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.wrongPassword,
          ),
        ),
      );
    });

    test('registerWithEmail rejects passwords under 8 characters', () async {
      final gateway = FakeAuthGateway();
      expect(
        () => gateway.registerWithEmail('new@example.com', '1234567'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.weakPassword,
          ),
        ),
      );
    });

    test('registerWithEmail returns unverified first-visit session', () async {
      final gateway = FakeAuthGateway();
      final session = await gateway.registerWithEmail(
        'new@example.com',
        'strong-password',
      );
      expect(session.status, AuthStatus.signedInUnverified);
      expect(session.isFirstVisit, isTrue);
    });

    test('continueAsGuest returns guest session', () async {
      final gateway = FakeAuthGateway();
      final session = await gateway.continueAsGuest();
      expect(session.status, AuthStatus.guest);
    });
  });
}
