import 'package:flutter_test/flutter_test.dart';

import './step/a_reflection_is_visible.dart';
import './step/i_dont_see_text.dart';
import './step/i_see_text.dart';
import './step/i_select_persona.dart';
import './step/i_tap_send_on_the_composer.dart';
import './step/i_tap_text.dart';
import './step/i_type_in_the_composer.dart';
import './step/notifications_spaces_bdd_helpers.dart';
import './step/the_belong_signed_in_demo_is_running.dart';
import './step/the_community_feed_demo_is_running.dart';

void main() {
  group('''Notifications and moderation safe returns''', () {
    testWidgets('''Notifications panel lists unread and read notices''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await iOpenTheNotificationsTab(tester);
      await iSeeText(tester, 'Notifications (2 unread)');
      await iSeeText(tester, 'New reply on your reflection');
      await iSeeText(tester, 'Direct message from Jordan');
      await iSeeText(tester, 'Weekly study guide ready');
    });
    testWidgets('''Empty notifications panel shows the caught-up state''', (
      tester,
    ) async {
      await theEmptyNotificationsDemoIsRunning(tester);
      await iOpenTheNotificationsTab(tester);
      await iSeeText(tester, 'No notifications yet');
      await iSeeText(tester, 'You are all caught up.');
    });
    testWidgets(
      '''Tapping a notice marks it read and follows the deep link''',
      (tester) async {
        await theBelongSignedInDemoIsRunning(tester);
        await iOpenTheNotificationsTab(tester);
        await iTapText(tester, 'Direct message from Jordan');
        await iSeeText(tester, 'Checking in before Sunday gathering.');
        await iOpenTheNotificationsTab(tester);
        await iSeeText(tester, 'Notifications (1 unread)');
      },
    );
    testWidgets('''Mark all read clears the unread heading''', (tester) async {
      await theBelongSignedInDemoIsRunning(tester);
      await iOpenTheNotificationsTab(tester);
      await iTapText(tester, 'Mark all read');
      await iSeeText(tester, 'Notifications');
      await iDontSeeText(tester, 'Notifications (2 unread)');
      await iDontSeeText(tester, 'Mark all read');
    });
    testWidgets('''Saving a reflection toggles the saved state''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await aReflectionIsVisible(tester, 'Keep this for later');
      await iTapText(tester, 'Save');
      await iSeeText(tester, 'Saved');
      await iTapText(tester, 'Saved');
      await iSeeText(tester, 'Save');
    });
    testWidgets('''Delete-account cancel returns without requesting deletion''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTapText(tester, 'Delete my account');
      await iSeeText(tester, 'Keep my account');
      await iTapText(tester, 'Keep my account');
      await iDontSeeText(tester, 'Keep my account');
      await iSeeText(tester, 'Delete my account');
      await iDontSeeText(
        tester,
        'Deletion requested. Nothing has been erased yet. A later step will finish this with you.',
      );
    });
    testWidgets('''Paused account delete cancel stays paused and undeleted''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTapText(tester, 'Pause account');
      await iTapText(tester, 'Delete my account');
      await iSeeText(tester, 'Keep my account');
      await iTapText(tester, 'Keep my account');
      await iSeeText(
        tester,
        'Your account is paused. People will not see you in the directory until you resume.',
      );
      await iSeeText(tester, 'Resume');
      await iSeeText(tester, 'Delete my account');
      await iDontSeeText(
        tester,
        'Deletion requested. Nothing has been erased yet. A later step will finish this with you.',
      );
    });
    testWidgets('''Report sheet cancel returns without saving a report''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iSelectPersona(tester, 'Alex');
      await iTypeInTheComposer(tester, 'Needs a look');
      await iTapSendOnTheComposer(tester);
      await iSelectPersona(tester, 'Maya');
      await iTapText(tester, 'Report');
      await iSeeText(tester, 'Tell us what is wrong');
      await iDismissTheReportSheet(tester);
      await iDontSeeText(tester, 'Tell us what is wrong');
      await iDontSeeText(tester, 'Report saved. A person will look at this.');
      await iSeeText(tester, 'Needs a look');
    });
  });
}
