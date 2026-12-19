// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/navigation/belong_bottom_nav.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);
  const tabNames = ['home', 'notifications', 'messages', 'search'];
  const systemInset = 48.0;

  Widget app(FeatureConfig config) {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(config),
        demoClockProvider.overrideWithValue(clock),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
  }

  Widget navHarness({SensoryMode mode = SensoryMode.sage, int unread = 0}) {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        unreadNotificationCountProvider.overrideWith((ref) => unread),
      ],
      child: MaterialApp(
        theme: refugeTheme(mode),
        home: const Scaffold(
          body: SizedBox.expand(),
          bottomNavigationBar: BelongBottomNav(),
        ),
      ),
    );
  }

  void setPhoneView(
    WidgetTester tester, {
    required Size size,
    double bottomInset = 0,
  }) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    tester.view.padding = FakeViewPadding(bottom: bottomInset);
    tester.view.viewPadding = FakeViewPadding(bottom: bottomInset);
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
  }

  double contrastRatio(Color a, Color b) {
    final first = a.computeLuminance();
    final second = b.computeLuminance();
    final lighter = first > second ? first : second;
    final darker = first > second ? second : first;
    return (lighter + 0.05) / (darker + 0.05);
  }

  Color paintedColor(WidgetTester tester, Finder finder) {
    final widget = tester.widget(finder);
    return switch (widget) {
      Text(:final style) => style?.color ?? const Color(0x00000000),
      Icon(:final color) => color ?? const Color(0x00000000),
      _ => throw StateError('Expected a Text or Icon at $finder'),
    };
  }

  testWidgets('community demo shows the four Belong tabs', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));

    expect(find.byKey(const Key('belong_bottom_nav')), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_tab_home')), findsOneWidget);
    expect(
      find.byKey(const Key('bottom_nav_tab_notifications')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('bottom_nav_tab_messages')), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_tab_search')), findsOneWidget);
    expect(find.text('Home'), findsOneWidget);
    expect(find.text('Notifications'), findsOneWidget);
    expect(find.text('Search'), findsOneWidget);
  });

  testWidgets('tapping Search marks that tab selected', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));

    await tester.tap(find.byKey(const Key('bottom_nav_tab_search')));
    await tester.pump();

    final search = tester.widget<Text>(
      find.byKey(const Key('bottom_nav_label_search')),
    );
    final home = tester.widget<Text>(
      find.byKey(const Key('bottom_nav_label_home')),
    );
    expect(search.style?.fontWeight, FontWeight.bold);
    expect(home.style?.fontWeight, FontWeight.w600);
    expect(find.text('Feed'), findsOneWidget);
    expect(find.byKey(const Key('feed_composer_field')), findsNothing);
  });

  testWidgets('bottom tabs expose a semantics tap action', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(navHarness());
      await tester.pump();
      final search = tester.getSemantics(
        find.byKey(const Key('bottom_nav_tab_search')),
      );
      expect(search.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      expect(search.label, 'Search tab');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('the bar stays a short strip and the body keeps height', (
    tester,
  ) async {
    await tester.pumpWidget(app(FeatureConfig.communityOnly));

    final navHeight = tester
        .getSize(find.byKey(const Key('belong_bottom_nav')))
        .height;
    final scaffoldHeight = tester.getSize(find.byType(Scaffold)).height;
    expect(navHeight, lessThan(scaffoldHeight / 2));
    expect(find.text('Sync inspector'), findsOneWidget);
  });

  testWidgets('courses only hides the Messages tab', (tester) async {
    await tester.pumpWidget(app(FeatureConfig.coursesOnly));

    expect(find.byKey(const Key('bottom_nav_tab_home')), findsOneWidget);
    expect(find.byKey(const Key('bottom_nav_tab_messages')), findsNothing);
    expect(find.text('Messages'), findsNothing);
  });

  testWidgets('tabs sit above a 48px Android system inset without overflow', (
    tester,
  ) async {
    setPhoneView(tester, size: const Size(412, 915), bottomInset: systemInset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(navHarness());
    await tester.pump();

    expect(tester.takeException(), isNull);
    final viewportHeight =
        tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final safeBottom = viewportHeight - systemInset;
    for (final name in tabNames) {
      final tab = tester.getRect(find.byKey(Key('bottom_nav_tab_$name')));
      expect(tab.bottom, lessThanOrEqualTo(safeBottom));
      expect(tab.top, greaterThanOrEqualTo(0));
      final label = tester.renderObject<RenderParagraph>(
        find.byKey(Key('bottom_nav_label_$name')),
      );
      expect(label.didExceedMaxLines, isFalse);
    }
  });

  testWidgets(
    'tab labels and icons meet WCAG AA contrast in every sensory theme',
    (tester) async {
      for (final mode in SensoryMode.values) {
        await tester.pumpWidget(navHarness(mode: mode));
        await tester.pump();

        final nav = tester.widget<Material>(
          find.byKey(const Key('belong_bottom_nav')),
        );
        final background = nav.color!;
        for (final name in tabNames) {
          for (final selected in [false, true]) {
            final other = name == 'home' ? 'search' : 'home';
            await tester.tap(
              find.byKey(Key('bottom_nav_tab_${selected ? name : other}')),
            );
            await tester.pump();
            final labelColor = paintedColor(
              tester,
              find.byKey(Key('bottom_nav_label_$name')),
            );
            final iconColor = paintedColor(
              tester,
              find.byKey(Key('bottom_nav_icon_$name')),
            );
            expect(
              contrastRatio(labelColor, background),
              greaterThanOrEqualTo(4.5),
              reason: '$mode $name label selected=$selected',
            );
            expect(
              contrastRatio(iconColor, background),
              greaterThanOrEqualTo(4.5),
              reason: '$mode $name icon selected=$selected',
            );
          }
        }
      }
    },
  );

  testWidgets(
    'unread badge sits on the Notifications icon and leaves the label clear',
    (tester) async {
      setPhoneView(tester, size: const Size(360, 800));
      await tester.pumpWidget(navHarness(unread: 2));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.text('Notifications'), findsOneWidget);
      expect(
        find.byKey(const Key('bottom_nav_notifications_badge')),
        findsOneWidget,
      );

      final badge = find.byKey(const Key('bottom_nav_notifications_badge'));
      expect(
        find.descendant(
          of: badge,
          matching: find.byKey(const Key('bottom_nav_icon_notifications')),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: badge,
          matching: find.byKey(const Key('bottom_nav_label_notifications')),
        ),
        findsNothing,
      );

      final label = tester.renderObject<RenderParagraph>(
        find.byKey(const Key('bottom_nav_label_notifications')),
      );
      expect(label.didExceedMaxLines, isFalse);
      expect(
        tester
            .getRect(find.byKey(const Key('bottom_nav_label_notifications')))
            .overlaps(tester.getRect(find.text('2'))),
        isFalse,
      );
      for (final name in tabNames) {
        final tab = tester.getRect(find.byKey(Key('bottom_nav_tab_$name')));
        expect(tab.width, greaterThan(0));
        expect(
          tester
              .getRect(find.byKey(Key('bottom_nav_label_$name')))
              .overlaps(tester.getRect(find.text('2'))),
          isFalse,
        );
      }
    },
  );
}
