// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Maya's directory row shows {text}
Future<void> mayasDirectoryRowShows(WidgetTester tester, String text) async {
  final row = find.byKey(const Key('member_directory_row_maya'));
  expect(row, findsOneWidget);
  expect(find.descendant(of: row, matching: find.text(text)), findsOneWidget);
}
