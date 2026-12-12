import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: a reflection {string} is visible
Future<void> aReflectionIsVisible(WidgetTester tester, String body) async {
  feedNotifier(tester).postReflection(body);
  await feedSettle(tester);
  expect(find.text(body), findsOneWidget);
}
