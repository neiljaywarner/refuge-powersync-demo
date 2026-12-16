// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/a_permanent_upload_rejection_occurs.dart';
import './step/i_see_text.dart';
import './step/the_powersync_wired_demo_is_running.dart';

void main() {
  group('''PowerSync connector and reactive store wiring''', () {
    testWidgets(
      '''Wired PowerSync store surfaces syncing state and live reflections''',
      (tester) async {
        await thePowersyncWiredDemoIsRunning(tester);
        await iSeeText(tester, 'Syncing...');
        await iSeeText(tester, 'Live synced reflection');
      },
    );
    testWidgets(
      '''Permanent upload rejection dead letters and appears in Sync inspector''',
      (tester) async {
        await aPermanentUploadRejectionOccurs(tester);
        await iSeeText(
          tester,
          'Rejected (403) PUT sanctuary_reflections (r-bad)',
        );
        await iSeeText(tester, 'Live · Synced');
      },
    );
  });
}
