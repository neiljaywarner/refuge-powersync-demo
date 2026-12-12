import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_testing/refuge_testing.dart';

/// Usage: the belong signed in demo is running
Future<void> theBelongSignedInDemoIsRunning(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        tenantPackProvider.overrideWithValue(TenantPack.belong),
        demoSignedInProvider.overrideWithValue(true),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}
