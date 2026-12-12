import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I type {string} in the thread composer
Future<void> iTypeInTheThreadComposer(WidgetTester tester, String text) async {
  feedThreadComposerBody = text;
}
