// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_testing/refuge_testing.dart';

import 'step/i_dont_see_text.dart';
import 'step/i_see_text.dart';

void main() {
  group('RefugeSemantics contract', () {
    test('published ids match the v1 baseline', () {
      expect(RefugeSemantics.published, refugeSemanticsContractBaseline);
    });
  });

  group('''Parity foundation semantics and tenant packs''', () {
    testWidgets('''Belong signed-in fixture exposes the feed tab id''', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            tenantPackProvider.overrideWithValue(TenantPack.belong),
            demoSignedInProvider.overrideWithValue(true),
          ],
          child: const RefugePowerSyncDemoApp(),
        ),
      );
      await tester.pumpAndSettle();
      final semantics = tester.ensureSemantics();
      try {
        RefugeSemantics.ensurePublished(RefugeSemantics.feedTab);
        expect(
          find.bySemanticsIdentifier(RefugeSemantics.feedTab),
          findsOneWidget,
        );
        await iSeeText(tester, 'Feed');
      } finally {
        semantics.dispose();
      }
    });

    test('''Published contract rejects a removed semantics id''', () {
      final broken = {...RefugeSemantics.published}..remove('feed_tab');
      final stillValid = refugeSemanticsContractBaseline.every(broken.contains);
      expect(stillValid, isFalse);
    });

    testWidgets('''Bema tenant title comes from the template pack''', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            tenantPackProvider.overrideWithValue(TenantPack.bema),
            demoSignedInProvider.overrideWithValue(true),
          ],
          child: const RefugePowerSyncDemoApp(),
        ),
      );
      await tester.pumpAndSettle();
      await iSeeText(tester, 'Bema Study Group');
      await iDontSeeText(tester, 'Belong');
    });
  });
}
