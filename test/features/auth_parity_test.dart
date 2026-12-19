import 'package:flutter_test/flutter_test.dart';

import './step/auth_sensory_bdd_helpers.dart';

void main() {
  group('''Auth error mapping and session contract''', () {
    testWidgets('''Wrong password shows friendly tenant copy''', (
      tester,
    ) async {
      await anUnsignedVisitor(tester);
      await theyAttemptSignInWithAWrongPassword(tester);
      await theySeeTheFriendlyWrongPasswordMessage(tester);
      await theyNeverSeeARawProviderError(tester);
    });
  });
}
