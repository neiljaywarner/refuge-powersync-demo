import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

import 'feed_demo_helpers.dart';

/// Usage: I tap send on the thread composer
Future<void> iTapSendOnTheThreadComposer(WidgetTester tester) async {
  final session = feedContainer(tester).read(demoSessionProvider);
  final reflectionId =
      session.openThreadReflectionId ?? session.reflections.last.id;
  feedPendingThreadSend = feedNotifier(
    tester,
  ).postCommentAsync(reflectionId: reflectionId, body: feedThreadComposerBody);
  await tester.pump();
}
