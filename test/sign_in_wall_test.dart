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
      'wrong password shows friendly copy and preserves email field',
      (tester) async {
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
        expect(find.text(copy.messageFor(.wrongPassword)), findsOneWidget);
        expect(find.textContaining('firebase_auth'), findsNothing);
        expect(find.text('member@example.com'), findsOneWidget);
      },
    );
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
