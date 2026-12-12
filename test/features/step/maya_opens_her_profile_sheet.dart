import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/features/member/member_profiles.dart';

/// Usage: Maya opens her profile sheet
Future<void> mayaOpensHerProfileSheet(WidgetTester tester) async {
  await tester.tap(find.byType(MemberProfileButton));
  await tester.pumpAndSettle();
}
