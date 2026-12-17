import 'package:flutter_test/flutter_test.dart';

/// Usage: Maya closes her profile sheet
Future<void> mayaClosesHerProfileSheet(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}
