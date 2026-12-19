// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/sensory/large_text_home.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_preferences.dart';
import 'package:refuge_powersync_demo/src/ui/demo_screen.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

import 'i_dont_see_text_containing.dart';
import 'i_see_text.dart';

/// Fixed clock shared by auth, large-text, and sensory BDD scenarios.
final authSensoryBddClock = DateTime.utc(2026, 12, 12, 10);

/// Phone-width surface used by the large-text layout scenario.
const authSensoryPhoneSize = Size(390, 844);

/// In-memory demo harness matching Belong V2 BDD: no live network.
Widget buildAuthSensoryDemo({
  bool signedIn = true,
  SensoryMode mode = SensoryMode.sage,
  FontScale fontScale = FontScale.medium,
  TenantThemePalette? tenant,
  bool reducedMotion = false,
}) {
  return ProviderScope(
    key: UniqueKey(),
    overrides: [
      featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      demoSignedInProvider.overrideWithValue(signedIn),
      demoClockProvider.overrideWithValue(authSensoryBddClock),
      sensoryModeProvider.overrideWith((ref) => mode),
      fontScaleProvider.overrideWith((ref) => fontScale),
      tenantPaletteProvider.overrideWith(
        (ref) => tenant ?? TenantThemePalette.demoDefault,
      ),
      reducedMotionOverrideProvider.overrideWith((ref) => reducedMotion),
      sensoryPersistenceProvider.overrideWith(
        (ref) => InMemorySensoryPersistence(),
      ),
    ],
    child: const RefugePowerSyncDemoApp(),
  );
}

ProviderContainer authSensoryContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(RefugeDemoScreen)));

ThemeData authSensoryTheme(WidgetTester tester) =>
    tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;

/// Usage: an unsigned visitor
Future<void> anUnsignedVisitor(WidgetTester tester) async {
  await tester.pumpWidget(buildAuthSensoryDemo(signedIn: false));
  await tester.pumpAndSettle();
}

/// Usage: they attempt sign-in with a wrong password
Future<void> theyAttemptSignInWithAWrongPassword(WidgetTester tester) async {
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
}

/// Usage: they see the friendly wrong-password message
Future<void> theySeeTheFriendlyWrongPasswordMessage(WidgetTester tester) async {
  await iSeeText(
    tester,
    'That password did not match. Please try again or reset it.',
  );
  await iSeeText(tester, 'Sign in required');
}

/// Usage: they never see a raw provider error
Future<void> theyNeverSeeARawProviderError(WidgetTester tester) async {
  await iDontSeeTextContaining(tester, 'firebase_auth');
  await iDontSeeTextContaining(tester, 'wrong-password');
  await iDontSeeTextContaining(tester, 'Exception');
  await iDontSeeTextContaining(tester, 'Invalid password');
}

/// Usage: the default sensory demo is running
Future<void> theDefaultSensoryDemoIsRunning(WidgetTester tester) async {
  await tester.pumpWidget(buildAuthSensoryDemo());
  await tester.pumpAndSettle();
}

/// Usage: the font scale is largest
Future<void> theFontScaleIsLargest(WidgetTester tester) async {
  authSensoryContainer(tester).read(fontScaleProvider.notifier).state =
      FontScale.largest;
  await tester.pumpAndSettle();
}

/// Usage: the home screen renders at phone width
Future<void> theHomeScreenRendersAtPhoneWidth(WidgetTester tester) async {
  tester.view.physicalSize = authSensoryPhoneSize;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpAndSettle();
}

/// Usage: the large text home layout is visible
Future<void> theLargeTextHomeLayoutIsVisible(WidgetTester tester) async {
  final semantics = tester.ensureSemantics();
  try {
    expect(find.byKey(LargeTextHomeLayout.layoutKey), findsOneWidget);
    expect(
      find.bySemanticsIdentifier('large_text_home_layout'),
      findsOneWidget,
    );
  } finally {
    semantics.dispose();
  }
}

/// Usage: the home screen has no layout overflow
Future<void> theHomeScreenHasNoLayoutOverflow(WidgetTester tester) async {
  await tester.pump();
  expect(tester.takeException(), isNull);
}

/// Usage: the sensory mode is sage
Future<void> theSensoryModeIsSage(WidgetTester tester) async {
  authSensoryContainer(tester).read(sensoryModeProvider.notifier).state =
      SensoryMode.sage;
  await tester.pumpAndSettle();
}

/// Usage: the home screen renders
Future<void> theHomeScreenRenders(WidgetTester tester) async {
  await tester.pumpAndSettle();
}

/// Usage: the scaffold uses sage theme tokens
Future<void> theScaffoldUsesSageThemeTokens(WidgetTester tester) async {
  expect(
    authSensoryTheme(tester).scaffoldBackgroundColor,
    refugeTheme(SensoryMode.sage).scaffoldBackgroundColor,
  );
}

/// Usage: the home screen has no hardcoded colors
Future<void> theHomeScreenHasNoHardcodedColors(WidgetTester tester) async {
  expect(SensoryLayoutGuard.demoScreenSource, isNot(contains('Color(')));
}

/// Usage: the tenant palette is alt_demo
Future<void> theTenantPaletteIsAltDemo(WidgetTester tester) async {
  authSensoryContainer(tester).read(tenantPaletteProvider.notifier).state =
      TenantThemePalette.altDemo;
  await tester.pumpAndSettle();
}

/// Usage: the scaffold uses the tenant sage primary color
Future<void> theScaffoldUsesTheTenantSagePrimaryColor(
  WidgetTester tester,
) async {
  expect(
    authSensoryTheme(tester).colorScheme.primary,
    TenantThemePalette.altDemo.sagePrimary,
  );
}

/// Usage: reduced motion is enabled
Future<void> reducedMotionIsEnabled(WidgetTester tester) async {
  authSensoryContainer(
    tester,
  ).read(reducedMotionOverrideProvider.notifier).state = true;
  await tester.pumpAndSettle();
}

/// Usage: a calm media post renders
Future<void> aCalmMediaPostRenders(WidgetTester tester) async {
  await tester.ensureVisible(find.byType(CalmMediaPost));
  await tester.pumpAndSettle();
  expect(find.byType(CalmMediaPost), findsOneWidget);
}

/// Usage: the calm media post shows a still image not animation
Future<void> theCalmMediaPostShowsAStillImageNotAnimation(
  WidgetTester tester,
) async {
  final semantics = tester.ensureSemantics();
  try {
    expect(find.byKey(const Key('calm_media_still')), findsOneWidget);
    expect(find.byKey(const Key('calm_media_motion')), findsNothing);
    expect(find.bySemanticsIdentifier('calm_media_still'), findsOneWidget);
    expect(find.bySemanticsIdentifier('calm_media_motion'), findsNothing);
  } finally {
    semantics.dispose();
  }
}
