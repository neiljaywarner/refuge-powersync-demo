// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/the_courses_only_demo_is_running.dart';
import './step/i_see_text.dart';
import './step/i_dont_see_text.dart';
import './step/the_community_only_demo_is_running.dart';
import './step/the_community_without_messages_demo_is_running.dart';

void main() {
  group('''refuge_ui demo modules''', () {
    testWidgets('''Courses only hides the community''', (tester) async {
      await theCoursesOnlyDemoIsRunning(tester);
      await iSeeText(tester, 'Courses');
      await iDontSeeText(tester, 'Community');
      await iDontSeeText(tester, 'Messages');
    });
    testWidgets('''Community only shows messages''', (tester) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await iSeeText(tester, 'Community');
      await iSeeText(tester, 'Messages');
      await iDontSeeText(tester, 'Courses');
    });
    testWidgets('''Community without messages hides messages''', (
      tester,
    ) async {
      await theCommunityWithoutMessagesDemoIsRunning(tester);
      await iSeeText(tester, 'Community');
      await iDontSeeText(tester, 'Messages');
      await iDontSeeText(tester, 'Send a message');
    });
  });
}
