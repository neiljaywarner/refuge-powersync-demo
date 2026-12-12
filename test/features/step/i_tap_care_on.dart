import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I tap care on {string}
Future<void> iTapCareOn(WidgetTester tester, String body) async {
  final id = reflectionIdFor(tester, body);
  feedNotifier(tester).toggleCare(id);
  await feedSettle(tester);
}
