import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: only one {string} post appears
Future<void> onlyOnePostAppears(WidgetTester tester, String text) async {
  await feedSettle(tester, const Duration(milliseconds: 300));
  expect(find.text(text), findsOneWidget);
}
