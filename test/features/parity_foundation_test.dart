// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning

import 'package:flutter_test/flutter_test.dart';

import './step/the_published_semantics_contract_matches_the_baseline.dart';
import './step/the_belong_signed_in_demo_is_running.dart';
import './step/the_semantics_id_is_exposed.dart';
import './step/i_see_text.dart';
import './step/a_semantics_id_is_removed_from_the_published_contract.dart';
import './step/the_contract_regression_test_fails.dart';
import './step/the_bema_tenant_demo_is_running.dart';
import './step/i_dont_see_text.dart';

void main() {
  group('''Parity foundation semantics and tenant packs''', () {
    testWidgets('''Published semantics ids match the frozen v1 baseline''', (
      tester,
    ) async {
      await thePublishedSemanticsContractMatchesTheBaseline(tester);
    });
    testWidgets('''Belong signed-in fixture exposes the feed tab id''', (
      tester,
    ) async {
      await theBelongSignedInDemoIsRunning(tester);
      await theSemanticsIdIsExposed(tester, 'feed_tab');
      await iSeeText(tester, "Feed");
    });
    testWidgets('''Published contract rejects a removed semantics id''', (
      tester,
    ) async {
      await aSemanticsIdIsRemovedFromThePublishedContract(tester);
      await theContractRegressionTestFails(tester);
    });
    testWidgets('''Bema tenant title comes from the template pack''', (
      tester,
    ) async {
      await theBemaTenantDemoIsRunning(tester);
      await iSeeText(tester, "Bema Study Group");
      await iDontSeeText(tester, "Belong");
    });
  });
}
