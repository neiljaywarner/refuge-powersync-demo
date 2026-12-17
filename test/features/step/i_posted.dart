import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I posted {string}
Future<void> iPosted(WidgetTester tester, String body) async {
  feedNotifier(tester).postReflection(body);
  await feedSettle(tester);
}
