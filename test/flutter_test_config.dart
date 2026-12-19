import 'dart:io';
import 'dart:isolate';

import 'package:refuge_powersync_demo/src/features/member/member_profile_storage_io.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';

/// Isolates member-profile JSON per test file so parallel `flutter test`
/// workers cannot reset another scenario's directory opt-out.
Future<void> testExecutable(Future<void> Function() testMain) async {
  debugDevChromeForTests = true;
  final dir = Directory.systemTemp.createTempSync(
    'refuge_member_profiles_${Isolate.current.hashCode}_',
  );
  testMemberProfileStoragePath = '${dir.path}/member_profiles.json';
  try {
    await testMain();
  } finally {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }
}
