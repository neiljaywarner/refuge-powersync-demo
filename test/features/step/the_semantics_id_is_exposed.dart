import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_testing/refuge_testing.dart';

/// Usage: the semantics id {string} is exposed
Future<void> theSemanticsIdIsExposed(WidgetTester tester, String id) async {
  final semantics = tester.ensureSemantics();
  try {
    RefugeSemantics.ensurePublished(id);
    expect(find.bySemanticsIdentifier(id), findsOneWidget);
  } finally {
    semantics.dispose();
  }
}
