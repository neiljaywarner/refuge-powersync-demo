// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/the_community_feed_demo_is_running.dart';
import './step/i_type_in_the_composer.dart';
import './step/i_tap_send_on_the_composer.dart';
import './step/the_composer_send_button_shows_a_spinner.dart';
import './step/i_tap_send_on_the_composer_again.dart';
import './step/only_one_post_appears.dart';
import './step/a_reflection_is_visible.dart';
import './step/i_tap_care_on.dart';
import './step/care_count_for_is.dart';
import './step/reflections_and_are_visible.dart';
import './step/i_pick_sort.dart';
import './step/the_feed_does_not_crash.dart';
import './step/i_posted.dart';
import './step/i_delete_my_post.dart';
import './step/i_dont_see_text.dart';
import './step/i_open_the_thread_for.dart';
import './step/i_type_in_the_thread_composer.dart';
import './step/i_tap_send_on_the_thread_composer.dart';
import './step/i_close_the_thread_sheet_before_send_completes.dart';
import './step/the_pending_reply_stays_queued.dart';

void main() {
  group('''Feed authoring and engagement''', () {
    Future<void> bddSetUp(WidgetTester tester) async {
      await theCommunityFeedDemoIsRunning(tester);
    }

    testWidgets('''Send shows a spinner and ignores a second tap''', (
      tester,
    ) async {
      await bddSetUp(tester);
      await iTypeInTheComposer(tester, 'Hello feed');
      await iTapSendOnTheComposer(tester);
      await theComposerSendButtonShowsASpinner(tester);
      await iTapSendOnTheComposerAgain(tester);
      await onlyOnePostAppears(tester, 'Hello feed');
    });
    testWidgets('''Care reaction toggles off''', (tester) async {
      await bddSetUp(tester);
      await aReflectionIsVisible(tester, 'Encourage');
      await iTapCareOn(tester, 'Encourage');
      await careCountForIs(tester, 'Encourage', 1);
      await iTapCareOn(tester, 'Encourage');
      await careCountForIs(tester, 'Encourage', 0);
    });
    testWidgets('''Every sort option reorders without crashing''', (
      tester,
    ) async {
      await bddSetUp(tester);
      await reflectionsAndAreVisible(tester, 'Alpha', 'Beta');
      await iPickSort(tester, 'Newest');
      await theFeedDoesNotCrash(tester);
      await iPickSort(tester, 'Oldest');
      await theFeedDoesNotCrash(tester);
      await iPickSort(tester, 'Most care');
      await theFeedDoesNotCrash(tester);
      await iPickSort(tester, 'Saved first');
      await theFeedDoesNotCrash(tester);
    });
    testWidgets('''Delete own post removes it from the feed''', (tester) async {
      await bddSetUp(tester);
      await iPosted(tester, 'Remove me');
      await iDeleteMyPost(tester, 'Remove me');
      await iDontSeeText(tester, 'Remove me');
    });
    testWidgets('''Pending reply survives closing the thread sheet''', (
      tester,
    ) async {
      await bddSetUp(tester);
      await aReflectionIsVisible(tester, 'Thread host');
      await iOpenTheThreadFor(tester, 'Thread host');
      await iTypeInTheThreadComposer(tester, 'Pending reply');
      await iTapSendOnTheThreadComposer(tester);
      await iCloseTheThreadSheetBeforeSendCompletes(tester);
      await thePendingReplyStaysQueued(tester);
    });
  });
}
