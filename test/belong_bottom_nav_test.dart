// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  Widget app(FeatureConfig config) {
    return ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(config),
        demoClockProvider.overrideWithValue(clock),
      ],
      child: const RefugePowerSyncDemoApp(),
    );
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
}
