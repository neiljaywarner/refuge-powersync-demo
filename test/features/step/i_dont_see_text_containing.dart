import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Asserts no visible [Text] or [RichText] contains [substring] (case-insensitive).
Future<void> iDontSeeTextContaining(
  WidgetTester tester,
  String substring,
) async {
  final needle = substring.toLowerCase();
  final textWidgets = find.byWidgetPredicate((widget) {
    if (widget is Text) {
      final data = widget.data ?? widget.textSpan?.toPlainText() ?? '';
      return data.toLowerCase().contains(needle);
    }
    if (widget is RichText) {
      return widget.text.toPlainText().toLowerCase().contains(needle);
    }
    return false;
  });
  expect(textWidgets, findsNothing);
}
