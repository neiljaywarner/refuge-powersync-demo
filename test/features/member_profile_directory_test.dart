// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/the_community_only_demo_is_running.dart';
import './step/the_search_tab_is_selected.dart';
import './step/maya_opens_her_profile_sheet.dart';
import './step/maya_sets_display_name_to.dart';
import './step/maya_saves_her_profile.dart';
import './step/maya_closes_her_profile_sheet.dart';
import './step/mayas_directory_row_shows.dart';
import './step/jordan_opts_out_of_the_member_directory.dart';
import './step/the_community_only_demo_is_reloaded.dart';
import './step/alex_opens_the_search_tab.dart';
import './step/jordan_is_not_in_the_member_directory.dart';
import './step/alex_taps_maya_in_the_member_directory.dart';
import './step/i_see_text.dart';

void main() {
  group('''Member profile and directory (Phase 1)''', () {
    testWidgets('''Saving a new display name updates the directory''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await theSearchTabIsSelected(tester);
      await mayaOpensHerProfileSheet(tester);
      await mayaSetsDisplayNameTo(tester, "Maya Field");
      await mayaSavesHerProfile(tester);
      await mayaClosesHerProfileSheet(tester);
      await mayasDirectoryRowShows(tester, "Maya Field");
    });
    testWidgets('''Directory opt-out hides a member and survives reload''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await jordanOptsOutOfTheMemberDirectory(tester);
      await theCommunityOnlyDemoIsReloaded(tester);
      await alexOpensTheSearchTab(tester);
      await jordanIsNotInTheMemberDirectory(tester);
    });
    testWidgets('''Another member's row opens their profile dialog''', (
      tester,
    ) async {
      await theCommunityOnlyDemoIsRunning(tester);
      await alexOpensTheSearchTab(tester);
      await alexTapsMayaInTheMemberDirectory(tester);
      await iSeeText(tester, "Listed in the member directory.");
    });
  });
}
