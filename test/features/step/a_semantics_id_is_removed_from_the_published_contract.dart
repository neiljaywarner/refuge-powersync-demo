import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_testing/refuge_testing.dart';

/// Whether a broken contract still covers the frozen baseline.
bool? contractRegressionStillValid;

/// Usage: a semantics id is removed from the published contract
Future<void> aSemanticsIdIsRemovedFromThePublishedContract(
  WidgetTester tester,
) async {
  final broken = {...RefugeSemantics.published}..remove('feed_tab');
  contractRegressionStillValid = refugeSemanticsContractBaseline.every(
    broken.contains,
  );
}
