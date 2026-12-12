// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'feed_demo_helpers.dart';

/// Usage: I pick sort {string}
Future<void> iPickSort(WidgetTester tester, String label) async {
  final sort = sortFromLabel(label);
  final chip = find.byKey(Key('feed_sort_${sort.name}'));
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await feedSettle(tester);
}
