import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I close the thread sheet before send completes
Future<void> iCloseTheThreadSheetBeforeSendCompletes(
  WidgetTester tester,
) async {
  await tester.pump(const Duration(milliseconds: 30));
  feedNotifier(tester).closeThread();
  await tester.pump();
}
