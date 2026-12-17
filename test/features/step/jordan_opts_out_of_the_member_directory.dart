// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

/// Usage: Jordan opts out of the member directory
Future<void> jordanOptsOutOfTheMemberDirectory(WidgetTester tester) async {
  await tester.tap(
    find.ancestor(of: find.text('Jordan'), matching: find.byType(TextButton)),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byType(MemberProfileButton));
  await tester.pumpAndSettle();
  final toggle = find.byType(SwitchListTile);
  await tester.ensureVisible(toggle);
  await tester.tap(toggle);
  await tester.pumpAndSettle();
  final save = find.text('Save profile');
  await tester.ensureVisible(save);
  await tester.tap(save);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}
