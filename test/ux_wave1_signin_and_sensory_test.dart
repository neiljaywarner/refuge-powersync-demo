// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/auth/auth_session.dart';
import 'package:refuge_powersync_demo/src/auth/sign_in_wall.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_settings_drawer.dart';

void main() {
  testWidgets('SignInWall supports password visibility toggle and keyboard submit', (tester) async {
    AuthSession? signedIn;
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            body: SignInWall(
              tenantName: 'Sanctuary Demo',
              onSessionChanged: (session) => signedIn = session,
            ),
          ),
        ),
      ),
    );

    expect(find.byType(Card), findsOneWidget);
    final passwordField = find.byKey(const Key('sign_in_password_field'));
    expect(tester.widget<TextField>(passwordField).obscureText, isTrue);

    await tester.tap(find.byKey(const Key('sign_in_password_visibility_toggle')));
    await tester.pump();
    expect(tester.widget<TextField>(passwordField).obscureText, isFalse);

    await tester.enterText(find.byKey(const Key('sign_in_email_field')), 'member@example.com');
    await tester.enterText(passwordField, 'valid-pass');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(signedIn, isNotNull);
  });

  testWidgets('SensorySettingsDrawer shows readable text-size labels and close button', (
    tester,
  ) async {
    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          home: Scaffold(
            key: scaffoldKey,
            drawer: const Drawer(child: SensorySettingsDrawer()),
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );

    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();

    expect(find.text('Standard'), findsOneWidget);
    expect(find.text('Largest (Clarity)'), findsOneWidget);
    expect(find.byKey(const Key('close_sensory_drawer_button')), findsOneWidget);

    await tester.tap(find.byKey(const Key('close_sensory_drawer_button')));
    await tester.pumpAndSettle();
    expect(find.byType(SensorySettingsDrawer), findsNothing);
  });
}
