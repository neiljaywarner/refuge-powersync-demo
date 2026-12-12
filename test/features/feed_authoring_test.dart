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

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  Widget feedApp({Duration sendDelay = const Duration(milliseconds: 120)}) {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoClockProvider.overrideWithValue(clock),
        feedAsyncDelayProvider.overrideWith((ref) => sendDelay),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  DemoSessionNotifier sessionNotifier(WidgetTester tester) {
    final scope = ProviderScope.containerOf(
      tester.element(find.byType(RefugeDemoScreen)),
    );
    return scope.read(demoSessionProvider.notifier);
  }

  Future<void> settle(WidgetTester tester, [Duration wait = Duration.zero]) async {
    await tester.pump();
    if (wait > Duration.zero) {
      await tester.pump(wait);
    }
  }

  Future<void> pumpFeed(WidgetTester tester) async {
    await tester.pumpWidget(feedApp());
    await settle(tester);
  }

  group('Feed authoring and engagement', () {
    testWidgets('Send shows a spinner and ignores a second tap', (
      tester,
    ) async {
      await pumpFeed(tester);
      await tester.enterText(
        find.byKey(const Key('feed_composer_field')),
        'Hello feed',
      );
      await tester.tap(find.byKey(const Key('feed_composer_send')));
      await tester.pump();
      expect(find.byType(CircularProgressIndicator), findsWidgets);
      await tester.tap(find.byKey(const Key('feed_composer_send')));
      await tester.pump();
      await settle(tester, const Duration(milliseconds: 200));
      expect(find.text('Hello feed'), findsOneWidget);
    });

    testWidgets('Care reaction toggles off', (tester) async {
      await pumpFeed(tester);
      final notifier = sessionNotifier(tester);
      notifier.postReflection('Encourage');
      await settle(tester);
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(RefugeDemoScreen)),
      );
      final id = scope.read(demoSessionProvider).reflections.single.id;
      notifier.toggleCare(id);
      expect(scope.read(demoSessionProvider).careCounts[id], 1);
      notifier.toggleCare(id);
      expect(scope.read(demoSessionProvider).careCounts[id], isNull);
    });

    testWidgets('Every sort option reorders without crashing', (tester) async {
      await pumpFeed(tester);
      final notifier = sessionNotifier(tester);
      notifier.postReflection('Alpha');
      notifier.postReflection('Beta');
      await settle(tester);
      for (final sort in FeedSort.values) {
        await tester.ensureVisible(find.byKey(Key('feed_sort_${sort.name}')));
        await tester.tap(find.byKey(Key('feed_sort_${sort.name}')));
        await settle(tester);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('Delete own post removes it from the feed', (tester) async {
      await pumpFeed(tester);
      final notifier = sessionNotifier(tester);
      notifier.postReflection('Remove me');
      await settle(tester);
      expect(find.text('Remove me'), findsOneWidget);
      final id = ProviderScope.containerOf(
        tester.element(find.byType(RefugeDemoScreen)),
      ).read(demoSessionProvider).reflections.single.id;
      notifier.deleteReflection(id);
      await settle(tester);
      expect(find.text('Remove me'), findsNothing);
    });

    testWidgets('Pending reply survives closing the thread sheet', (
      tester,
    ) async {
      await tester.pumpWidget(
        feedApp(sendDelay: const Duration(milliseconds: 250)),
      );
      await settle(tester);
      final notifier = sessionNotifier(tester);
      notifier.postReflection('Thread host');
      final scope = ProviderScope.containerOf(
        tester.element(find.byType(RefugeDemoScreen)),
      );
      final reflectionId =
          scope.read(demoSessionProvider).reflections.single.id;
      notifier.openThread(reflectionId);
      final pending = notifier.postCommentAsync(
        reflectionId: reflectionId,
        body: 'Pending reply',
      );
      await tester.pump(const Duration(milliseconds: 30));
      notifier.closeThread();
      final mid = scope.read(demoSessionProvider);
      expect(mid.comments.single.body, 'Pending reply');
      expect(mid.pendingCommentIds, isNotEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      await pending;
      await settle(tester);
    });
  });
}
