// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/notifications/notifications_provider.dart';

import 'feed_demo_helpers.dart';
import 'i_tap_send_on_the_composer.dart';

/// Long body used by the composer edge-case scenario.
const longComposerReflection =
    'A long quiet reflection that keeps going so the composer can hold more '
    'than a short sentence without dropping the draft or posting twice.';

/// Usage: the empty notifications demo is running
Future<void> theEmptyNotificationsDemoIsRunning(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoSignedInProvider.overrideWithValue(true),
        notificationsProvider.overrideWith(
          (ref) => NotificationsNotifier(const []),
        ),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}

/// Usage: I open the Notifications tab
Future<void> iOpenTheNotificationsTab(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('bottom_nav_tab_notifications')));
  await tester.pumpAndSettle();
  final heading = find.textContaining('Notifications');
  if (heading.evaluate().isNotEmpty) {
    await tester.ensureVisible(heading.first);
    await tester.pumpAndSettle();
  }
}

/// Usage: I dismiss the report sheet
Future<void> iDismissTheReportSheet(WidgetTester tester) async {
  await tester.tapAt(const Offset(8, 8));
  await tester.pumpAndSettle();
}

/// Usage: I send the composer and wait
Future<void> iSendTheComposerAndWait(WidgetTester tester) async {
  await iTapSendOnTheComposer(tester);
  await feedSettle(tester, const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}

/// Usage: I select the Study space
Future<void> iSelectTheStudySpace(WidgetTester tester) async {
  final studyCard = find.byKey(const Key('spaces_directory_card_space-study'));
  await tester.ensureVisible(studyCard);
  await tester.tap(studyCard);
  await tester.pumpAndSettle();
}

/// Usage: I select all spaces
Future<void> iSelectAllSpaces(WidgetTester tester) async {
  final allSpaces = find.byKey(const Key('spaces_filter_all'));
  await tester.ensureVisible(allSpaces);
  await tester.tap(allSpaces);
  await tester.pumpAndSettle();
}

/// Usage: I type a long reflection in the composer
Future<void> iTypeALongReflectionInTheComposer(WidgetTester tester) async {
  final field = find.byKey(const Key('feed_composer_field'));
  await tester.ensureVisible(field);
  await tester.enterText(field, longComposerReflection);
  await tester.pump();
}

/// Usage: the long reflection appears once
Future<void> theLongReflectionAppearsOnce(WidgetTester tester) async {
  await feedSettle(tester, const Duration(milliseconds: 300));
  expect(find.text(longComposerReflection), findsOneWidget);
}

/// Usage: the composer has no attach-media control
Future<void> theComposerHasNoAttachMediaControl(WidgetTester tester) async {
  final semantics = tester.ensureSemantics();
  try {
    expect(
      find.bySemanticsIdentifier('composer_add_meme_button'),
      findsNothing,
    );
    expect(find.text('Attach media'), findsNothing);
    expect(
      find.bySemanticsIdentifier('reflection_composer_input'),
      findsOneWidget,
    );
    expect(
      find.bySemanticsIdentifier('publish_reflection_button'),
      findsOneWidget,
    );
  } finally {
    semantics.dispose();
  }
}
