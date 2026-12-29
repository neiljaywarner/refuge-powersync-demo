// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

void main() {
  Widget buildSignedOutApp() {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoSignedInProvider.overrideWithValue(false),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  group('RefugePowerSyncDemoApp dark-box user journey', () {
    testWidgets('invalid password stays on sign-in wall with friendly copy', (tester) async {
      await tester.pumpWidget(buildSignedOutApp());
      await tester.pumpAndSettle();

      expect(find.text('Sign in required'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const Key('sign_in_email_field')));
      await tester.enterText(find.byKey(const Key('sign_in_email_field')), 'member@example.com');
      await tester.ensureVisible(find.byKey(const Key('sign_in_password_field')));
      await tester.enterText(find.byKey(const Key('sign_in_password_field')), 'wrong-password');
      await tester.ensureVisible(find.byKey(const Key('sign_in_submit_button')));
      await tester.tap(find.byKey(const Key('sign_in_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('Sign in required'), findsOneWidget);
      expect(
        find.text('That password did not match. Please try again or reset it.'),
        findsOneWidget,
      );
    });

    testWidgets('valid sign-in unlocks feed, reflection authoring, and messages', (tester) async {
      await tester.pumpWidget(buildSignedOutApp());
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const Key('sign_in_email_field')));
      await tester.enterText(find.byKey(const Key('sign_in_email_field')), 'member@example.com');
      await tester.ensureVisible(find.byKey(const Key('sign_in_password_field')));
      await tester.enterText(find.byKey(const Key('sign_in_password_field')), 'correct-password');
      await tester.ensureVisible(find.byKey(const Key('sign_in_submit_button')));
      await tester.tap(find.byKey(const Key('sign_in_submit_button')));
      await tester.pumpAndSettle();

      expect(find.text('Sign in required'), findsNothing);

      await tester.ensureVisible(find.byKey(const Key('feed_composer_field')));
      await tester.enterText(
        find.byKey(const Key('feed_composer_field')),
        'Dark-box reflection after sign-in.',
      );
      await tester.ensureVisible(find.byKey(const Key('feed_composer_send')));
      await tester.tap(find.byKey(const Key('feed_composer_send')));
      await tester.pumpAndSettle();
      expect(find.text('Dark-box reflection after sign-in.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
      await tester.pump();
      expect(find.text('Send a message'), findsOneWidget);
    });
  });
}
