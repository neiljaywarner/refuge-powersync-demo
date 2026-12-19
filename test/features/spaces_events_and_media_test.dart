import 'package:flutter_test/flutter_test.dart';

import './step/i_dont_see_text.dart';
import './step/i_see_text.dart';
import './step/i_tap_send_on_the_composer.dart';
import './step/i_type_in_the_composer.dart';
import './step/maya_selects_the_prayer_space.dart';
import './step/notifications_spaces_bdd_helpers.dart';
import './step/the_belong_signed_in_demo_is_running.dart';
import './step/the_bema_tenant_pack_demo_is_running.dart';
import './step/the_community_feed_demo_is_running.dart';

void main() {
  group('''Spaces, weekly study, and composer media edges''', () {
    testWidgets('''Spaces directory lists sanctuary spaces in sort order''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await iSeeText(tester, 'Reading table');
      await iSeeText(tester, 'Prayer');
      await iSeeText(tester, 'Study');
      await iSeeText(tester, 'All spaces');
    });
    testWidgets('''Bema weekly study card is visible on the home feed''', (
      tester,
    ) async {
      await theBemaTenantPackDemoIsRunning(tester);
      await iSeeText(tester, 'Weekly Study Gathering');
    });
    testWidgets('''Switching spaces hides reflections from other spaces''', (
      tester,
    ) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTypeInTheComposer(tester, 'A reading table note');
      await iSendTheComposerAndWait(tester);
      await iSeeText(tester, 'A reading table note');
      await mayaSelectsThePrayerSpace(tester);
      await iTypeInTheComposer(tester, 'A prayer space note');
      await iSendTheComposerAndWait(tester);
      await iSeeText(tester, 'A prayer space note');
      await iDontSeeText(tester, 'A reading table note');
      await iSelectTheStudySpace(tester);
      await iDontSeeText(tester, 'A prayer space note');
      await iDontSeeText(tester, 'A reading table note');
      await iSelectAllSpaces(tester);
      await iSeeText(tester, 'A reading table note');
      await iSeeText(tester, 'A prayer space note');
    });
    testWidgets('''Empty composer submit is refused''', (tester) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTapSendOnTheComposer(tester);
      await tester.pump();
      await iSeeText(tester, 'Write something before sending.');
      await iSeeText(tester, 'No notes yet');
    });
    testWidgets('''Long composer input still publishes once''', (tester) async {
      await theCommunityFeedDemoIsRunning(tester);
      await iTypeALongReflectionInTheComposer(tester);
      await iSendTheComposerAndWait(tester);
      await theLongReflectionAppearsOnce(tester);
    });
    testWidgets(
      '''Empty calm media stays collapsed and composer attach is absent''',
      (tester) async {
        await theBelongSignedInDemoIsRunning(tester);
        await iDontSeeText(tester, 'Calm media');
        await iDontSeeText(tester, 'Attach media');
        await theComposerHasNoAttachMediaControl(tester);
      },
    );
  });
}
