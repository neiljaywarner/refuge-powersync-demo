// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

/// Usage: Maya sets display name to {"..."}
Future<void> mayaSetsDisplayNameTo(WidgetTester tester, String name) async {
  final field = find.descendant(
    of: find.byType(MemberProfileSheet),
    matching: find.byKey(const Key(MemberSemantics.profileDisplayNameField)),
  );
  await tester.enterText(field, name);
  await tester.pump();
}
