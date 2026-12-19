// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/spaces/spaces_directory.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/feed/feed_widgets.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

import 'features/step/tenant_pack_harness.dart';

void main() {
  testWidgets('spaces directory exposes Slice 5 tile and tab identifiers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            communitySpacesProvider.overrideWithValue(
              demoCommunitySpacesFixture,
            ),
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
          ],
          child: MaterialApp(
            theme: refugeTheme(SensoryMode.sage),
            home: const Scaffold(
              body: SingleChildScrollView(child: SpacesDirectory()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsIdentifier('spaces_tab'), findsOneWidget);
      expect(
        tester.getSemantics(find.bySemanticsIdentifier('spaces_tab')).hint,
        'Fellowship spaces that filter the home feed',
      );
      expect(find.bySemanticsIdentifier('space_tile_notes'), findsOneWidget);
      expect(find.bySemanticsIdentifier('space_tile_prayer'), findsOneWidget);
      expect(find.bySemanticsIdentifier('space_tile_study'), findsOneWidget);
      final studyTile = tester.getSemantics(
        find.bySemanticsIdentifier('space_tile_study'),
      );
      final studyData = studyTile.getSemanticsData();
      expect(studyTile.hint, 'Toggles the Study feed filter');
      expect(studyData.flagsCollection.isButton, isTrue);
      expect(studyData.hasAction(SemanticsAction.tap), isTrue);
      expect(studyTile.label, 'Study. Passages and questions');
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('Bema weekly study card exposes this-week identifiers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      final pack = readTenantPack('bema');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            bundledTenantPackProvider.overrideWith(
              () => PinnedBundledTenantPack(pack),
            ),
          ],
          child: MaterialApp(
            theme: refugeTheme(SensoryMode.sage),
            home: const Scaffold(body: WeeklyStudyCard()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.bySemanticsIdentifier('bema_this_week_card'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.bySemanticsIdentifier('bema_this_week_card'))
            .hint,
        'This week\'s study gathering title and discussion prompt.',
      );
      expect(
        find.bySemanticsIdentifier('bema_weekly_post_body'),
        findsOneWidget,
      );
      expect(find.bySemanticsIdentifier('bema_weekly_join_call'), findsNothing);
      expect(find.text('Weekly Study Gathering'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('feed composer keeps the Slice 4 reflection input identifier', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
          ],
          child: MaterialApp(
            theme: refugeTheme(SensoryMode.sage),
            home: const Scaffold(body: FeedComposer()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.bySemanticsIdentifier('reflection_composer_input'),
        findsOneWidget,
      );
      expect(
        tester
            .getSemantics(
              find.bySemanticsIdentifier('reflection_composer_input'),
            )
            .hint,
        'Write a reflection for the feed',
      );
      expect(
        find.bySemanticsIdentifier('publish_reflection_button'),
        findsOneWidget,
      );
      expect(
        find.bySemanticsIdentifier('composer_add_meme_button'),
        findsNothing,
      );
    } finally {
      semantics.dispose();
    }
  });
}
