import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

/// Usage: the community only demo is reloaded
Future<void> theCommunityOnlyDemoIsReloaded(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}
