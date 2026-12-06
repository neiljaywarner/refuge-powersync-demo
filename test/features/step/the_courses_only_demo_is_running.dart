import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

/// Usage: the courses only demo is running
Future<void> theCoursesOnlyDemoIsRunning(WidgetTester tester) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.coursesOnly),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
}
