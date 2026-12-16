import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/data/powersync_store.dart';
import 'package:refuge_powersync_demo/src/data/refuge_powersync_connector.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';

import 'the_powersync_wired_demo_is_running.dart';

/// Usage: a permanent upload rejection occurs
Future<void> aPermanentUploadRejectionOccurs(WidgetTester tester) async {
  final store = FakeSanctuarySyncStore();
  addTearDown(store.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoSignedInProvider.overrideWithValue(true),
        sanctuarySyncStoreProvider.overrideWithValue(store),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  store.emitHealth(.live);
  store.emitPending(0);
  store.emitDeadLetter(
    DeadLetterWrite(
      op: 'PUT',
      table: 'sanctuary_reflections',
      id: 'r-bad',
      status: 403,
      message: 'Forbidden cross-owner write',
      recordedAt: DateTime.utc(2026, 12, 15),
    ),
  );
  await tester.pump();
}
