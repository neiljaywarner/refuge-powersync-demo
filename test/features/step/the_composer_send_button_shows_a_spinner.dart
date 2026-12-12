// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: the composer send button shows a spinner
Future<void> theComposerSendButtonShowsASpinner(WidgetTester tester) async {
  expect(find.byType(CircularProgressIndicator), findsWidgets);
}
