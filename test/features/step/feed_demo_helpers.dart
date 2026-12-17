// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/spaces/feed_engagement.dart';
import 'package:refuge_powersync_demo/src/ui/demo_screen.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

/// Fixed clock shared by feed BDD steps.
final feedBddClock = DateTime.utc(2026, 12, 6, 20, 31);

/// Async reply under test for the pending-thread scenario.
Future<void>? feedPendingThreadSend;

/// Body typed into the thread composer for the active scenario.
String feedThreadComposerBody = '';

/// Demo shell for feed scenarios.
Widget buildFeedDemo({
  Duration sendDelay = const Duration(milliseconds: 250),
}) => ProviderScope(
  overrides: [
    featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
    demoClockProvider.overrideWithValue(feedBddClock),
    feedAsyncDelayProvider.overrideWith((ref) => sendDelay),
  ],
  child: const RefugePowerSyncDemoApp(),
);

Future<void> feedSettle(
  WidgetTester tester, [
  Duration wait = Duration.zero,
]) async {
  await tester.pump();
  if (wait > Duration.zero) {
    await tester.pump(wait);
  }
}

ProviderContainer feedContainer(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(RefugeDemoScreen)));

DemoSessionNotifier feedNotifier(WidgetTester tester) =>
    feedContainer(tester).read(demoSessionProvider.notifier);

String reflectionIdFor(WidgetTester tester, String body) =>
    feedContainer(tester)
        .read(demoSessionProvider)
        .reflections
        .firstWhere((note) => note.body == body)
        .id;

FeedSort sortFromLabel(String label) =>
    FeedSort.values.firstWhere((sort) => sort.label == label);
