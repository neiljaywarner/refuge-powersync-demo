// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/spaces/spaces_directory.dart';
import 'package:refuge_powersync_demo/src/ui/demo_screen.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

void main() {
  final clock = DateTime.utc(2026, 12, 6, 20, 31);

  testWidgets(
    'submitting with Prayer selected keeps the new reflection visible',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            demoSignedInProvider.overrideWithValue(true),
            demoClockProvider.overrideWithValue(clock),
            feedAsyncDelayProvider.overrideWithValue(Duration.zero),
          ],
          child: const RefugePowerSyncDemoApp(),
        ),
      );
      await tester.pumpAndSettle();

      final prayerCard = find.byKey(
        const Key('spaces_directory_card_space-prayer'),
      );
      await tester.ensureVisible(prayerCard);
      await tester.tap(prayerCard);
      await tester.pumpAndSettle();

      const body = 'A prayer for the filtered feed';
      final field = find.byKey(const Key('feed_composer_field'));
      await tester.ensureVisible(field);
      await tester.enterText(field, body);
      final send = find.byKey(const Key('feed_composer_send'));
      await tester.ensureVisible(send);
      await tester.tap(send);
      await tester.pumpAndSettle();

      expect(find.text(body), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(RefugeDemoScreen)),
      );
      expect(container.read(selectedSpaceIdProvider), 'space-prayer');
      expect(
        container.read(demoSessionProvider).reflections.single.spaceId,
        'space-prayer',
      );
    },
  );
}
