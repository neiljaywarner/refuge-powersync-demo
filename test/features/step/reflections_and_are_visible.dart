import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: reflections {string} and {string} are visible
Future<void> reflectionsAndAreVisible(
  WidgetTester tester,
  String first,
  String second,
) async {
  final notifier = feedNotifier(tester);
  notifier.postReflection(first);
  notifier.postReflection(second);
  await feedSettle(tester);
  expect(find.text(first), findsOneWidget);
  expect(find.text(second), findsOneWidget);
}
