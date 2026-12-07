import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

/// Usage: the community without messages demo is running
Future<void> theCommunityWithoutMessagesDemoIsRunning(
  WidgetTester tester,
) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(
          FeatureConfig.communityWithoutDirectMessages,
        ),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
}
