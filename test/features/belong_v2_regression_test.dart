// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/the_belong_signed_in_demo_is_running.dart';
import './step/the_semantics_id_is_exposed.dart';
import './step/i_see_text.dart';
import './step/the_community_feed_demo_is_running.dart';
import './step/i_type_in_the_composer.dart';
import './step/i_tap_send_on_the_composer.dart';
import './step/only_one_post_appears.dart';
import './step/a_reflection_is_visible.dart';
import './step/i_tap_care_on.dart';
import './step/care_count_for_is.dart';
import './step/i_open_the_thread_for.dart';
import './step/i_type_in_the_thread_composer.dart';
import './step/i_tap_send_on_the_thread_composer.dart';
import './step/i_close_the_thread_sheet_before_send_completes.dart';
import './step/the_pending_reply_stays_queued.dart';
import './step/i_posted.dart';
import './step/i_delete_my_post.dart';
import './step/i_dont_see_text.dart';
import './step/the_community_only_demo_is_running.dart';
import './step/alex_opens_the_search_tab.dart';
import './step/alex_taps_maya_in_the_member_directory.dart';
import './step/the_community_without_messages_demo_is_running.dart';
import './step/the_powersync_wired_demo_is_running.dart';
import './step/the_belong_tenant_pack_demo_is_running.dart';
import './step/maya_opens_her_profile_sheet.dart';
import './step/the_about_dialog_is_shown.dart';
import './step/i_tap_text.dart';
import './step/i_select_persona.dart';
import './step/the_scrollable_direct_messages_list_is_shown.dart';
import './step/i_scroll_until_i_see_text.dart';
import './step/maya_opens_the_messages_tab.dart';
import './step/maya_selects_the_prayer_space.dart';

void main() {
  group('''Belong V2 daily journeys''', () {
    testWidgets('''Signed-in home exposes the feed and Belong navigation''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await theSemanticsIdIsExposed(tester, 'feed_tab');
      await theSemanticsIdIsExposed(tester, 'belong_bottom_nav');
      await iSeeText(tester, 'Feed');
      await iSeeText(tester, 'Home');
      await iSeeText(tester, 'Notifications');
      await iSeeText(tester, 'Search');
    });
    testWidgets('''Member posts a reflection on the home feed''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTypeInTheComposer(tester, 'A quiet morning note');
      await iTapSendOnTheComposer(tester);
      await onlyOnePostAppears(tester, 'A quiet morning note');
    });
    testWidgets('''Care reaction can be added to a reflection''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await aReflectionIsVisible(tester, 'Hold this gently');
      await iTapCareOn(tester, 'Hold this gently');
      await careCountForIs(tester, 'Hold this gently', 1);
    });
    testWidgets('''Reply stays queued when the thread sheet closes''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await aReflectionIsVisible(tester, 'Thread host');
      await iOpenTheThreadFor(tester, 'Thread host');
      await iTypeInTheThreadComposer(tester, 'I hear you');
      await iTapSendOnTheThreadComposer(tester);
      await iCloseTheThreadSheetBeforeSendCompletes(tester);
      await thePendingReplyStaysQueued(tester);
    });
    testWidgets('''Member can delete their own post''', (tester) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iPosted(tester, 'Remove me from the feed');
      await iDeleteMyPost(tester, 'Remove me from the feed');
      await iDontSeeText(tester, 'Remove me from the feed');
    });
    testWidgets('''Search tab opens another member profile''', (tester) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await alexOpensTheSearchTab(tester);
      await alexTapsMayaInTheMemberDirectory(tester);
      await iSeeText(tester, 'Listed in the member directory.');
    });
    testWidgets('''Messages stay hidden when the module is off''', (
      tester,
    ) async {
      await theCommunityWithoutMessagesDemoIsRunning(tester);
      await iSeeText(tester, 'Community');
      await iDontSeeText(tester, 'Messages');
      await iDontSeeText(tester, 'Send a message');
    });
    testWidgets('''Mocked PowerSync store surfaces a live reflection''', (
      tester,
    ) async {
      await thePowersyncWiredDemoIsRunning(tester);
      await iSeeText(tester, 'Syncing...');
      await iSeeText(tester, 'Live synced reflection');
    });
    testWidgets('''Belong tenant pack keeps Harbor Circle copy''', (
      tester,
    ) async {
      await theBelongTenantPackDemoIsRunning(tester);
      await iSeeText(tester, 'Harbor Circle');
      await iDontSeeText(tester, 'Weekly Study Gathering');
    });
  });
  group('''Belong V2 merged member journeys''', () {
    testWidgets('''Profile editing sheet exposes display name and save''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await mayaOpensHerProfileSheet(tester);
      await iSeeText(tester, 'Display name');
      await iSeeText(tester, 'Save profile');
      await iSeeText(tester, 'Listed in member directory');
    });
    testWidgets('''About dialog shows the tenant name and build stamp''', (
      tester,
    ) async {
      await theAboutDialogIsShown(tester);
      await iSeeText(tester, 'Belong');
      await iSeeText(tester, 'Build 0.1.0');
      await iSeeText(tester, 'Close');
    });
    testWidgets('''Pausing an account shows the paused banner''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTapText(tester, 'Pause account');
      await iSeeText(
        tester,
        'Your account is paused. People will not see you in the directory until you resume.',
      );
      await iSeeText(tester, 'Resume');
    });
    testWidgets('''Delete-account confirm can be cancelled''', (tester) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTapText(tester, 'Delete my account');
      await iSeeText(tester, 'Keep my account');
      await iTapText(tester, 'Keep my account');
      await iDontSeeText(tester, 'Keep my account');
      await iSeeText(tester, 'Delete my account');
    });
    testWidgets('''Report sheet stays reachable and submits a calm reason''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iSelectPersona(tester, 'Alex');
      await iTypeInTheComposer(tester, 'Needs a look');
      await iTapSendOnTheComposer(tester);
      await iSelectPersona(tester, 'Maya');
      await iTapText(tester, 'Report');
      await iSeeText(tester, 'Tell us what is wrong');
      await iTapText(tester, 'This feels harmful');
      await iTapText(tester, 'Send report');
      await iSeeText(tester, 'Report saved. A person will look at this.');
    });
    testWidgets('''Direct messages list scrolls to the last matching row''', (
      tester,
    ) async {
      await theScrollableDirectMessagesListIsShown(tester);
      await iSeeText(tester, 'Note 1');
      await iScrollUntilISeeText(tester, 'Note 20');
      await iSeeText(tester, 'Note 20');
    });
    testWidgets('''Messages tab shows the empty direct-message state''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await mayaOpensTheMessagesTab(tester);
      await iSeeText(tester, 'No messages yet');
    });
    testWidgets('''Spaces directory lists sanctuary spaces in sort order''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await iSeeText(tester, 'Reading table');
      await iSeeText(tester, 'Prayer');
      await iSeeText(tester, 'Study');
    });
    testWidgets('''Space-filtered composer keeps a new reflection visible''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await mayaSelectsThePrayerSpace(tester);
      await iTypeInTheComposer(tester, 'A prayer for the filtered feed');
      await iTapSendOnTheComposer(tester);
      await onlyOnePostAppears(tester, 'A prayer for the filtered feed');
    });
  });
  group('''Pending Belong V2 M2 specs''', () {
    testWidgets(
      '''[#83] Messages tab lists direct_messages with sender name and body''',
      (tester) async {
        await theCommunityOnlyDemoIsRunning(tester);
        await iSeeText(tester, 'Maya sent a message');
      },
      skip: true,
    );
    testWidgets('''[#101] Saving a cropped avatar updates the profile once''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await iSeeText(tester, 'Change photo');
    }, skip: true);
    testWidgets(
      '''[#107] Undo restores a deleted post within the undo window''',
      (tester) async {
        await theCommunityFeedDemoIsRunning(tester);
        await iPosted(tester, 'Bring this back');
        await iDeleteMyPost(tester, 'Bring this back');
        await iSeeText(tester, 'Undo');
      },
      skip: true,
    );
  });
}
