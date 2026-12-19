import 'package:flutter_test/flutter_test.dart';

import './step/auth_sensory_bdd_helpers.dart';

void main() {
  group('''Large text accessibility layout''', () {
    Future<void> bddSetUp(WidgetTester tester) async {
      await theDefaultSensoryDemoIsRunning(tester);
    }

    testWidgets(
      '''Largest font scale uses the large-text home layout without overflow''',
      (tester) async {
        await bddSetUp(tester);
        await theFontScaleIsLargest(tester);
        await theHomeScreenRendersAtPhoneWidth(tester);
        await theLargeTextHomeLayoutIsVisible(tester);
        await theHomeScreenHasNoLayoutOverflow(tester);
      },
    );
  });
}
