import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I open the thread for {string}
Future<void> iOpenTheThreadFor(WidgetTester tester, String body) async {
  final id = reflectionIdFor(tester, body);
  feedNotifier(tester).openThread(id);
}
