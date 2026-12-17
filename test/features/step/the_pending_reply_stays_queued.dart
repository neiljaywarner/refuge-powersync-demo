import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

import 'feed_demo_helpers.dart';

/// Usage: the pending reply stays queued
Future<void> thePendingReplyStaysQueued(WidgetTester tester) async {
  final mid = feedContainer(tester).read(demoSessionProvider);
  expect(mid.comments.single.body, feedThreadComposerBody);
  expect(mid.pendingCommentIds, isNotEmpty);
  await tester.pump(const Duration(milliseconds: 300));
  await feedPendingThreadSend;
  await feedSettle(tester);
}
