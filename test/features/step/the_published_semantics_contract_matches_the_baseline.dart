import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_testing/refuge_testing.dart';

/// Usage: the published semantics contract matches the baseline
Future<void> thePublishedSemanticsContractMatchesTheBaseline(
  WidgetTester tester,
) async {
  expect(RefugeSemantics.published, refugeSemanticsContractBaseline);
}
