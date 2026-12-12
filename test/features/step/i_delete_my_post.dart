import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I delete my post {string}
Future<void> iDeleteMyPost(WidgetTester tester, String body) async {
  final id = reflectionIdFor(tester, body);
  feedNotifier(tester).deleteReflection(id);
  await feedSettle(tester);
}
