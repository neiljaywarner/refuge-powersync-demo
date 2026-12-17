import 'dart:io';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profile_storage_io.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

String? _bddProfileStoragePath;

/// Usage: the community only demo is running
Future<void> theCommunityOnlyDemoIsRunning(WidgetTester tester) async {
  _bddProfileStoragePath ??=
      '${Directory.systemTemp.createTempSync('bdd_member_profiles_').path}/member_profiles.json';
  final storageFile = File(_bddProfileStoragePath!);
  if (storageFile.existsSync()) storageFile.deleteSync();
  testMemberProfileStoragePath = _bddProfileStoragePath;
  resetMemberProfileDeviceStore();
  await tester.pumpWidget(
    ProviderScope(
      key: UniqueKey(),
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}
