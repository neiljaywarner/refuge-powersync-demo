// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/moderation/moderation.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/moderation/moderation_controls.dart';

import 'features/step/feed_demo_helpers.dart';

void useTallSurface(WidgetTester tester) {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pump();
  await tester.tap(finder);
  await tester.pump();
}

Future<void> openAccountSettings(WidgetTester tester) async {
  if (find.byKey(const Key('account_pause')).evaluate().isEmpty &&
      find.byKey(const Key('account_delete')).evaluate().isEmpty) {
    await tapOn(tester, find.byKey(const Key('account_settings')));
    await tester.pumpAndSettle();
  }
}

Future<void> pauseAccountFromSettings(WidgetTester tester) async {
  await openAccountSettings(tester);
  await tapOn(tester, find.byKey(const Key('account_pause')));
  await tester.pumpAndSettle();
  await tapOn(tester, find.byKey(const Key('account_pause_confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('blocked author notes disappear and return on unblock', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(buildFeedDemo(sendDelay: Duration.zero));
    await feedSettle(tester);

    await tapOn(tester, find.widgetWithText(TextButton, 'Alex'));
    await tester.enterText(
      find.byKey(const Key('feed_composer_field')),
      'Alex note',
    );
    await tapOn(tester, find.byKey(const Key('feed_composer_send')));
    await feedSettle(tester);
    expect(find.text('Alex note'), findsOneWidget);
    await feedNotifier(tester).postCommentAsync(
      reflectionId: reflectionIdFor(tester, 'Alex note'),
      body: 'Alex reply',
    );
    await tester.pump();
    expect(find.text('Alex reply'), findsOneWidget);

    await tapOn(tester, find.widgetWithText(TextButton, 'Maya'));
    await tapOn(tester, find.text('Block Alex'));
    expect(find.text('Alex note'), findsNothing);
    expect(find.text('Alex reply'), findsNothing);

    await tapOn(tester, find.byKey(const Key('unblock_alex')));
    expect(find.text('Alex note'), findsOneWidget);
    expect(find.text('Alex reply'), findsOneWidget);
  });

  testWidgets('reporting a reflection stores one calm reason', (tester) async {
    useTallSurface(tester);
    await tester.pumpWidget(buildFeedDemo(sendDelay: Duration.zero));
    await feedSettle(tester);
    await tapOn(tester, find.widgetWithText(TextButton, 'Alex'));
    await tester.enterText(
      find.byKey(const Key('feed_composer_field')),
      'Needs a look',
    );
    await tapOn(tester, find.byKey(const Key('feed_composer_send')));
    await feedSettle(tester);

    await tapOn(tester, find.widgetWithText(TextButton, 'Maya'));
    await tapOn(tester, find.text('Report'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('This feels harmful'));
    await tester.pump();
    await tester.tap(find.byKey(const Key('report_submit')));
    await tester.pumpAndSettle();

    final reports = feedContainer(tester).read(moderationProvider).reports;
    expect(reports, hasLength(1));
    expect(reports.single.reason, ReportReason.harmful);
    expect(
      find.text('Report saved. A person will look at this.'),
      findsOneWidget,
    );
  });

  testWidgets('pause and resume show the banner and restore the directory', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(buildFeedDemo());
    await feedSettle(tester);
    await pauseAccountFromSettings(tester);
    expect(find.byKey(const Key('account_paused_banner')), findsOneWidget);

    await tapOn(tester, find.widgetWithText(TextButton, 'Alex'));
    await tapOn(tester, find.byKey(const Key('bottom_nav_tab_search')));
    expect(find.byKey(const Key('member_directory_row_maya')), findsNothing);
    expect(find.byKey(const Key('member_directory_row_alex')), findsOneWidget);

    await tapOn(tester, find.widgetWithText(TextButton, 'Maya'));
    await tapOn(tester, find.byKey(const Key('account_resume')));
    expect(find.byKey(const Key('account_paused_banner')), findsNothing);
  });

  testWidgets('delete confirm shows a spinner and ignores a second tap', (
    tester,
  ) async {
    useTallSurface(tester);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          demoClockProvider.overrideWithValue(feedBddClock),
          feedAsyncDelayProvider.overrideWith((ref) => Duration.zero),
          moderationDelayProvider.overrideWithValue(
            const Duration(milliseconds: 400),
          ),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    await feedSettle(tester);
    await openAccountSettings(tester);
    await tapOn(tester, find.byKey(const Key('account_delete')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('delete_my_account_confirm_field')),
      'DELETE',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('account_delete_confirm')));
    await tester.pump();
    expect(find.byKey(const Key('account_delete_spinner')), findsOneWidget);
    await tester.tap(find.byKey(const Key('account_delete_confirm')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    final state = feedContainer(tester).read(moderationProvider);
    expect(state.standingFor('maya'), AccountStanding.deletionRequested);
    expect(
      state.queue.where((row) => row.table == 'account_standings'),
      hasLength(1),
    );
    expect(find.byKey(const Key('account_deletion_notice')), findsOneWidget);
  });

  testWidgets(
    'paused member who requests deletion stays hidden from other directories',
    (tester) async {
      useTallSurface(tester);
      await tester.pumpWidget(buildFeedDemo());
      await feedSettle(tester);
      await pauseAccountFromSettings(tester);
      await openAccountSettings(tester);
      await tapOn(tester, find.byKey(const Key('account_delete')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('delete_my_account_confirm_field')),
        'DELETE',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('account_delete_confirm')));
      await tester.pumpAndSettle();

      await tapOn(tester, find.widgetWithText(TextButton, 'Alex'));
      await tapOn(tester, find.byKey(const Key('bottom_nav_tab_search')));
      expect(find.byKey(const Key('member_directory_row_maya')), findsNothing);
      expect(
        find.byKey(const Key('member_directory_row_alex')),
        findsOneWidget,
      );

      await tapOn(tester, find.widgetWithText(TextButton, 'Maya'));
      await tapOn(tester, find.byKey(const Key('bottom_nav_tab_search')));
      expect(
        find.byKey(const Key('member_directory_row_maya')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'report sheet stays reachable on a short viewport with large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) => TextButton(
                  onPressed: () => showReportSheet(
                    context: context,
                    ref: ref,
                    kind: ReportedContentKind.reflection,
                    targetId: 'note-1',
                    authorId: 'alex',
                  ),
                  child: const Text('Open report'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open report'));
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(find.text('Tell us what is wrong'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('report_submit')));
      await tester.pump();
      expect(find.byKey(const Key('report_submit')), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.ensureVisible(find.text('This feels harmful'));
      await tester.tap(find.text('This feels harmful'));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('report_submit')));
      await tester.tap(find.byKey(const Key('report_submit')));
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(
        tester.element(find.text('Open report')),
      );
      expect(container.read(moderationProvider).reports, hasLength(1));
    },
  );
}
