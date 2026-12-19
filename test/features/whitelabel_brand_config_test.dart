// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/the_bema_tenant_pack_demo_is_running.dart';
import './step/i_dont_see_text.dart';
import './step/i_dont_see_text_containing.dart';
import './step/i_see_text.dart';
import './step/the_belong_tenant_pack_demo_is_running.dart';

void main() {
  group('''White-label brand config and tenant packs''', () {
    testWidgets('''Bema pack hides Belong sensory wording''', (tester) async {
      await theBemaTenantPackDemoIsRunning(tester);
      await iDontSeeText(tester, 'Welcome to Belong');
      await iDontSeeTextContaining(tester, 'fellowship');
      await iDontSeeTextContaining(tester, 'autism');
      await iDontSeeTextContaining(tester, 'sensory');
      await iSeeText(tester, 'Weekly Study Gathering');
    });
    testWidgets('''Direct messages flag removes the Messages tab''', (
      tester,
    ) async {
      await theBemaTenantPackDemoIsRunning(tester);
      await iDontSeeText(tester, 'Messages');
    });
    testWidgets('''Belong pack hides Bema seed strings''', (tester) async {
      await theBelongTenantPackDemoIsRunning(tester);
      await iDontSeeText(tester, 'Weekly Study Gathering');
      await iDontSeeText(tester, 'Weekly Discussion');
      await iSeeText(tester, 'Welcome to Belong');
    });
  });
}
