// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Maya opens the Messages tab
Future<void> mayaOpensTheMessagesTab(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('bottom_nav_label_messages')));
  await tester.pumpAndSettle();
}
