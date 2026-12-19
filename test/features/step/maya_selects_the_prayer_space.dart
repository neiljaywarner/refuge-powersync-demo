// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Usage: Maya selects the Prayer space
Future<void> mayaSelectsThePrayerSpace(WidgetTester tester) async {
  final prayerCard = find.byKey(
    const Key('spaces_directory_card_space-prayer'),
  );
  await tester.ensureVisible(prayerCard);
  await tester.tap(prayerCard);
  await tester.pumpAndSettle();
}
