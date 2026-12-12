import 'package:flutter_test/flutter_test.dart';

/// Usage: Maya saves her profile
Future<void> mayaSavesHerProfile(WidgetTester tester) async {
  await tester.tap(find.text('Save profile'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}
