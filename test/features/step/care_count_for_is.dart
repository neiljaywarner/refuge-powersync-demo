import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

import 'feed_demo_helpers.dart';

/// Usage: care count for {string} is {int}
Future<void> careCountForIs(WidgetTester tester, String body, int count) async {
  final id = reflectionIdFor(tester, body);
  final careCounts = feedContainer(tester).read(demoSessionProvider).careCounts;
  if (count == 0) {
    expect(careCounts[id], isNull);
  } else {
    expect(careCounts[id], count);
  }
  expect(find.text('Care ($count)'), findsOneWidget);
}
