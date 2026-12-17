import 'package:flutter_test/flutter_test.dart';

import 'tenant_pack_harness.dart';

/// Usage: the Belong tenant pack demo is running
Future<void> theBelongTenantPackDemoIsRunning(WidgetTester tester) async {
  await pumpTenantPackDemo(tester, 'belong');
}
