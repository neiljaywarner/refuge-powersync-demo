// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  Widget app({required bool signedIn}) {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoSignedInProvider.overrideWithValue(signedIn),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  testWidgets('signed-out communityOnly hides messages and send', (
    tester,
  ) async {
    await tester.pumpWidget(app(signedIn: false));

    expect(find.text('Sign in required'), findsOneWidget);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
    await tester.pump();
    expect(find.text('Send a message'), findsNothing);
    expect(find.text('No messages yet'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is IconButton &&
            widget.onPressed == null &&
            widget.tooltip == 'Sign in to open profile',
      ),
      findsOneWidget,
    );
  });

  testWidgets('signed-in communityOnly shows send message', (tester) async {
    await tester.pumpWidget(app(signedIn: true));
    await tester.pumpAndSettle();

    expect(find.text('Sign in required'), findsNothing);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
    await tester.pump();
    expect(find.text('Send a message'), findsOneWidget);
  });

  testWidgets('wrong password shows friendly error and stays signed out', (
    tester,
  ) async {
    await tester.pumpWidget(app(signedIn: false));
    await tester.pumpAndSettle();

    final emailField = find.byKey(const Key('sign_in_email_field'));
    await tester.ensureVisible(emailField);
    await tester.enterText(emailField, 'member@example.com');
    final passwordField = find.byKey(const Key('sign_in_password_field'));
    await tester.ensureVisible(passwordField);
    await tester.enterText(passwordField, 'wrong-password');
    final submitButton = find.byKey(const Key('sign_in_submit_button'));
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(find.text('Sign in required'), findsOneWidget);
    expect(
      find.text('That password did not match. Please try again or reset it.'),
      findsOneWidget,
    );
  });

  testWidgets('valid credentials sign in via AuthGateway and unlock feed', (
    tester,
  ) async {
    await tester.pumpWidget(app(signedIn: false));
    await tester.pumpAndSettle();

    final emailField = find.byKey(const Key('sign_in_email_field'));
    await tester.ensureVisible(emailField);
    await tester.enterText(emailField, 'member@example.com');
    final passwordField = find.byKey(const Key('sign_in_password_field'));
    await tester.ensureVisible(passwordField);
    await tester.enterText(passwordField, 'correct-password');
    final submitButton = find.byKey(const Key('sign_in_submit_button'));
    await tester.ensureVisible(submitButton);
    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(find.text('Sign in required'), findsNothing);
    await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
    await tester.pump();
    expect(find.text('Send a message'), findsOneWidget);
  });
}
