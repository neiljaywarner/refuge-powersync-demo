// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: I type {string} in the composer
Future<void> iTypeInTheComposer(WidgetTester tester, String text) async {
  final field = find.byKey(const Key('feed_composer_field'));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
}
