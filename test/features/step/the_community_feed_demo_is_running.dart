import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: the community feed demo is running
Future<void> theCommunityFeedDemoIsRunning(WidgetTester tester) async {
  feedPendingThreadSend = null;
  feedThreadComposerBody = '';
  await tester.pumpWidget(buildFeedDemo());
  await feedSettle(tester);
}
