import 'package:flutter_test/flutter_test.dart';

import 'tenant_pack_harness.dart';

/// Usage: the Bema tenant pack demo is running
Future<void> theBemaTenantPackDemoIsRunning(WidgetTester tester) async {
  await pumpTenantPackDemo(tester, 'bema');
}
