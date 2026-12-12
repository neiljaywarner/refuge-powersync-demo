// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: I tap send on the composer again
Future<void> iTapSendOnTheComposerAgain(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('feed_composer_send')));
  await tester.pump();
}
