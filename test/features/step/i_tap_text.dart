import 'package:flutter_test/flutter_test.dart';

/// Usage: I tap {string} text
Future<void> iTapText(WidgetTester tester, String text) async {
  final target = find.text(text);
  await tester.ensureVisible(target.first);
  await tester.pump();
  await tester.tap(target.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}
