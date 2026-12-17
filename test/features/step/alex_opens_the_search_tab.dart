// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Alex opens the Search tab
Future<void> alexOpensTheSearchTab(WidgetTester tester) async {
  await tester.tap(
    find.ancestor(of: find.text('Alex'), matching: find.byType(TextButton)),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('bottom_nav_label_search')));
  await tester.pumpAndSettle();
}
