// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: I select persona {string}
Future<void> iSelectPersona(WidgetTester tester, String label) async {
  final persona = find.widgetWithText(TextButton, label);
  await tester.ensureVisible(persona);
  await tester.tap(persona);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
}
