import 'dart:async';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/auth/auth_error.dart';
import 'package:refuge_powersync_demo/src/auth/auth_session.dart';
import 'package:refuge_powersync_demo/src/auth/sign_in_wall.dart';
import 'package:refuge_powersync_demo/src/auth/verification_banner.dart';

void main() {
  group('SignInWall', () {
    testWidgets('shows tenant name and allows guest skip', (tester) async {
      AuthSession? latestSession;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SignInWall(
                tenantName: 'Sanctuary Demo',
                onSessionChanged: (session) => latestSession = session,
              ),
            ),
          ),
        ),
      );

      expect(find.textContaining('Sanctuary Demo'), findsOneWidget);
      expect(find.byKey(const Key('sign_in_email_field')), findsOneWidget);
      expect(find.byKey(const Key('sign_in_password_field')), findsOneWidget);

      await tester.tap(find.byKey(const Key('guest_skip_button')));
      await tester.pumpAndSettle();

      expect(latestSession?.status, AuthStatus.guest);
    });

    testWidgets(
      'wrong password shows friendly copy once in semantics and preserves email field',
      (tester) async {
        final semantics = tester.ensureSemantics();
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              home: Scaffold(
                body: SignInWall(
                  tenantName: 'Sanctuary Demo',
                  onSessionChanged: (_) {},
                ),
              ),
            ),
          ),
        );

        await tester.enterText(
          find.byKey(const Key('sign_in_email_field')),
          'member@example.com',
        );
        await tester.enterText(
          find.byKey(const Key('sign_in_password_field')),
          'wrong-password',
        );

        await tester.tap(find.byKey(const Key('sign_in_submit_button')));
        await tester.pumpAndSettle();

        const copy = AuthErrorCopy.tenantDefault();
        final expectedError = copy.messageFor(.wrongPassword);
        expect(find.text(expectedError), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp(RegExp.escape(expectedError))),
          findsOneWidget,
        );
        expect(
          tester.getSemantics(find.text(expectedError)).label,
          expectedError,
        );
        expect(find.textContaining('firebase_auth'), findsNothing);
        expect(find.text('member@example.com'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          tester
              .widget<FilledButton>(
                find.byKey(const Key('sign_in_submit_button')),
              )
              .onPressed,
          isNotNull,
        );
        semantics.dispose();
      },
    );

    testWidgets('sign-in failure after disposal does not throw', (
      tester,
    ) async {
      final gateway = _PendingAuthGateway();

      await tester.pumpWidget(_wall(gateway, onSessionChanged: _noopSession));

      await tester.tap(find.byKey(const Key('sign_in_submit_button')));
      await tester.pump();
      await _removeWall(tester);

      gateway.signIn.completeError(const AuthException(.unknown));
      await tester.pump();

      expect(tester.takeException(), isNull);
    });

    testWidgets('sign-in success after disposal does not report a session', (
      tester,
    ) async {
      final gateway = _PendingAuthGateway();
      var calls = 0;

      await tester.pumpWidget(_wall(gateway, onSessionChanged: (_) => calls++));

      await tester.tap(find.byKey(const Key('sign_in_submit_button')));
      await tester.pump();
      await _removeWall(tester);

      gateway.signIn.complete(
        const AuthSession(
          status: .signedInVerified,
          email: 'member@example.com',
        ),
      );
      await tester.pump();

      expect(calls, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('guest skip failure shows friendly copy and stays signed out', (
      tester,
    ) async {
      AuthSession? latestSession;

      await tester.pumpWidget(
        _wall(
          _FailingGuestAuthGateway(),
          onSessionChanged: (session) => latestSession = session,
        ),
      );

      await tester.tap(find.byKey(const Key('guest_skip_button')));
      await tester.pumpAndSettle();

      const copy = AuthErrorCopy.tenantDefault();
      expect(find.text(copy.messageFor(.unknown)), findsOneWidget);
      expect(latestSession, isNull);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(
        tester
            .widget<TextButton>(find.byKey(const Key('guest_skip_button')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('guest skip after disposal does not report a session', (
      tester,
    ) async {
      final gateway = _PendingAuthGateway();
      var calls = 0;

      await tester.pumpWidget(_wall(gateway, onSessionChanged: (_) => calls++));

      await tester.tap(find.byKey(const Key('guest_skip_button')));
      await tester.pump();
      await _removeWall(tester);

      gateway.guest.complete(const AuthSession(status: .guest));
      await tester.pump();

      expect(calls, 0);
      expect(tester.takeException(), isNull);
    });
  });

  group('VerificationBanner', () {
    testWidgets('shows for unverified session and hides for verified', (
      tester,
    ) async {
      var resent = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VerificationBanner(
              session: const AuthSession(
                status: .signedInUnverified,
                email: 'new@example.com',
              ),
              onResend: () async => resent = true,
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('verification_banner')), findsOneWidget);
      await tester.tap(find.byKey(const Key('resend_verification_button')));
      await tester.pumpAndSettle();
      expect(resent, isTrue);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: VerificationBanner(
              session: const AuthSession(
                status: .signedInVerified,
                email: 'verified@example.com',
              ),
              onResend: () async {},
            ),
          ),
        ),
      );

      expect(find.byKey(const Key('verification_banner')), findsNothing);
    });
  });
}

void _noopSession(AuthSession session) {}

Widget _wall(
  AuthGateway gateway, {
  required ValueChanged<AuthSession> onSessionChanged,
}) {
  return ProviderScope(
    overrides: [authGatewayProvider.overrideWithValue(gateway)],
    child: MaterialApp(
      home: Scaffold(
        body: SignInWall(
          tenantName: 'Sanctuary Demo',
          onSessionChanged: onSessionChanged,
        ),
      ),
    ),
  );
}

Future<void> _removeWall(WidgetTester tester) {
  return tester.pumpWidget(
    const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
  );
}

class _FailingGuestAuthGateway implements AuthGateway {
  @override
  Future<AuthSession> signInWithEmail(String email, String password) {
    throw UnimplementedError();
  }

  @override
  Future<AuthSession> continueAsGuest() async {
    throw const AuthException(.unknown);
  }

  @override
  Future<AuthSession> registerWithEmail(String email, String password) {
    throw UnimplementedError();
  }

  @override
  Future<void> resendVerification() {
    throw UnimplementedError();
  }

  @override
  Future<void> sendPasswordReset(String email) {
    throw UnimplementedError();
  }

  @override
  Future<void> signOut() {
    throw UnimplementedError();
  }
}

class _PendingAuthGateway implements AuthGateway {
  final signIn = Completer<AuthSession>();
  final guest = Completer<AuthSession>();

  @override
  Future<AuthSession> signInWithEmail(String email, String password) =>
      signIn.future;

  @override
  Future<AuthSession> continueAsGuest() => guest.future;

  @override
  Future<AuthSession> registerWithEmail(String email, String password) {
    throw UnimplementedError();
  }

  @override
  Future<void> resendVerification() {
    throw UnimplementedError();
  }

  @override
  Future<void> sendPasswordReset(String email) {
    throw UnimplementedError();
  }

  @override
  Future<void> signOut() {
    throw UnimplementedError();
  }
}
