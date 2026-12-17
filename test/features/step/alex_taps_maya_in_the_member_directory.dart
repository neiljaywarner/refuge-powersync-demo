// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Alex taps Maya in the member directory
Future<void> alexTapsMayaInTheMemberDirectory(WidgetTester tester) async {
  final row = find.byKey(const Key('member_directory_row_maya'));
  await tester.ensureVisible(row);
  await tester.tap(row);
  await tester.pumpAndSettle();
}
