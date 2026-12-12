import 'package:flutter_test/flutter_test.dart';

import 'a_semantics_id_is_removed_from_the_published_contract.dart';

/// Usage: the contract regression test fails
Future<void> theContractRegressionTestFails(WidgetTester tester) async {
  expect(contractRegressionStillValid, isFalse);
}
