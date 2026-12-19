import 'dart:io';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:patrol_finders/patrol_finders.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/courses/courses_panel.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

class _PinnedBundledTenantPack extends ActiveBundledTenantPack {
  _PinnedBundledTenantPack(this.pack);

  final BundledTenantPack pack;

  @override
  BundledTenantPack build() => pack;
}

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  Widget app(FeatureConfig config) {
    final bundled = BundledTenantPack.minimal(config);
    return ProviderScope(
      overrides: [
        bundledTenantPackProvider.overrideWith(
          () => _PinnedBundledTenantPack(bundled),
        ),
        featureConfigProvider.overrideWithValue(config),
        demoSignedInProvider.overrideWithValue(true),
        demoClockProvider.overrideWithValue(clock),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  patrolWidgetTest('courses only hides community, messages, and notes', (
    $,
  ) async {
    await $.tester.pumpWidget(app(FeatureConfig.coursesOnly));
    expect($('Courses'), findsOneWidget);
    expect($('Community'), findsNothing);
    expect($('Messages'), findsNothing);
    expect($('Send the same note twice'), findsNothing);
    expect(find.byType(CoursesPanel), findsOneWidget);
    expect(find.text(CoursesPanel.lessonLine), findsOneWidget);
    expect(find.byType(EmptyStateCard), findsNothing);
  });

  patrolWidgetTest('community only shows the feed and messages', ($) async {
    await $.tester.pumpWidget(app(FeatureConfig.communityOnly));
    expect($('Community'), findsOneWidget);
    expect($('Messages'), findsAtLeastNWidgets(1));
    expect($('Courses'), findsNothing);
    expect(find.byType(SanctuarySpaceHeader), findsOneWidget);
    expect($('Notes'), findsOneWidget);
  });

  patrolWidgetTest('community without messages hides the message pane', (
    $,
  ) async {
    await $.tester.pumpWidget(
      app(FeatureConfig.communityWithoutDirectMessages),
    );
    expect($('Community'), findsOneWidget);
    expect($('Messages'), findsNothing);
    expect($('Send a message'), findsNothing);
    expect($('Courses'), findsNothing);
  });

  testWidgets('swapping the theme repaints the scaffold', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    Color background() {
      return tester
          .widget<MaterialApp>(find.byType(MaterialApp))
          .theme!
          .scaffoldBackgroundColor;
    }

    final sage = background();
    expect(sage, refugeTheme(SensoryMode.sage).scaffoldBackgroundColor);
    await tester.tap(find.bySemanticsIdentifier('sensory_theme_toggle_button'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('High Contrast'));
    await tester.pump();
    final contrast = background();
    expect(contrast, isNot(sage));
    expect(contrast, refugeTheme(SensoryMode.contrast).scaffoldBackgroundColor);
  });

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
  }

  testWidgets('the double-tap button leaves one note and one inspector row', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tapVisible(tester, find.text('Send the same note twice'));
    await tester.pump();
    expect(find.text('A quiet note'), findsOneWidget);
    expect(find.textContaining('by Maya'), findsOneWidget);
    expect(find.text('PUT sanctuary_reflections'), findsOneWidget);
  });

  testWidgets('Alex is the author after the persona switch', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tester.tap(find.text('Alex'));
    await tester.pump();
    expect(find.text('Writing as Alex'), findsOneWidget);
    await tapVisible(tester, find.text('Send the same note twice'));
    await tester.pump();
    expect(find.textContaining('by Alex'), findsOneWidget);
  });

  testWidgets('comments off hides the reply action', (tester) async {
    await tester.pumpWidget(
      app(
        const FeatureConfig(
          courses: false,
          community: true,
          directMessages: false,
          comments: false,
        ),
      ),
    );
    expect(find.text('Add a reply'), findsNothing);
  });

  // "Add a reply" is the sync demo shortcut: it calls [DemoSessionNotifier.addReply]
  // immediately (not the thread composer) and queues one PUT sanctuary_comments row.
  testWidgets('a reply shows under the note and in the inspector', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tapVisible(tester, find.text('Send the same note twice'));
    await tester.pump();
    await tapVisible(tester, find.text('Add a reply'));
    await tester.pump();
    expect(find.text('PUT sanctuary_comments'), findsOneWidget);
    expect(find.text('A nested reply'), findsOneWidget);
  });

  testWidgets('send a message shows the note', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
    await tester.pump();
    final sendButton = find.text('Send a message');
    await tester.ensureVisible(sendButton);
    await tester.tap(sendButton);
    await tester.pump();
    expect(find.text('Hello Alex'), findsOneWidget);
    expect(find.text('PUT direct_messages'), findsOneWidget);
  });

  testWidgets('the offline chip toggles the queue label', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    expect(find.text('Live · Synced'), findsOneWidget);
    await tester.tap(find.byType(LiveSyncStatusChip));
    await tester.pump();
    expect(find.text('Offline Queue'), findsOneWidget);
  });

  test('metrics copy and lerp stay on the token values', () {
    const metrics = RefugeMetrics.sage;
    expect(metrics.copyWith().gap, metrics.gap);
    expect(metrics.copyWith(pad: 4, gap: 2, radius: 1).radius, 1);
    expect(
      metrics.lerp(RefugeMetrics.contrast, 1).pad,
      RefugeMetrics.contrast.pad,
    );
    expect(metrics.lerp(null, 0.5).radius, metrics.radius);
    expect(metrics.corner, isA<BorderRadius>());
  });

  testWidgets('a theme without metrics fails closed', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    expect(
      () => RefugeMetrics.of(tester.element(find.byType(SizedBox))),
      throwsStateError,
    );
  });

  test('demo screens do not hardcode paint', () {
    final source = File('lib/src/ui/demo_screen.dart').readAsStringSync();
    expect(source, isNot(contains('Color(')));
    expect(source, isNot(contains('TextStyle(')));
    expect(source, isNot(contains('EdgeInsets')));
    expect(source, isNot(contains('BorderRadius')));
    expect(source, isNot(contains('fontSize')));
  });

  testWidgets('M5 Maestro semantics identifiers render cleanly', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));
    for (final id in const [
      'sync_status_chip',
      'persona_maya',
      'persona_alex',
      'persona_jordan',
      'add_reply_button',
    ]) {
      expect(
        find.byWidgetPredicate(
          (w) => w is Semantics && w.properties.identifier == id,
        ),
        findsOneWidget,
      );
    }
  });
}
