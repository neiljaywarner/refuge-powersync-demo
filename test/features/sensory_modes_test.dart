import 'package:flutter_test/flutter_test.dart';

import './step/auth_sensory_bdd_helpers.dart';

void main() {
  group('''Sensory theme modes''', () {
    Future<void> bddSetUp(WidgetTester tester) async {
      await theDefaultSensoryDemoIsRunning(tester);
    }

    testWidgets('''Sage mode paints from theme tokens''', (tester) async {
      await bddSetUp(tester);
      await theSensoryModeIsSage(tester);
      await theHomeScreenRenders(tester);
      await theScaffoldUsesSageThemeTokens(tester);
      await theHomeScreenHasNoHardcodedColors(tester);
    });
    testWidgets('''Tenant palette overrides mode colors''', (tester) async {
      await bddSetUp(tester);
      await theSensoryModeIsSage(tester);
      await theTenantPaletteIsAltDemo(tester);
      await theHomeScreenRenders(tester);
      await theScaffoldUsesTheTenantSagePrimaryColor(tester);
    });
    testWidgets('''Reduced motion hides the empty calm media frame''', (
      tester,
    ) async {
      await bddSetUp(tester);
      await reducedMotionIsEnabled(tester);
      await aCalmMediaPostRenders(tester);
      await theCalmMediaPostShowsAStillImageNotAnimation(tester);
    });
  });
}
