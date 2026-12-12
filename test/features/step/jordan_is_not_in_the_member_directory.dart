// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Jordan is not in the member directory
Future<void> jordanIsNotInTheMemberDirectory(WidgetTester tester) async {
  expect(find.byKey(const Key('member_directory_row_jordan')), findsNothing);
}
