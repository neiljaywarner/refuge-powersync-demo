import 'package:flutter_test/flutter_test.dart';

/// Usage: the feed does not crash
Future<void> theFeedDoesNotCrash(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
}
