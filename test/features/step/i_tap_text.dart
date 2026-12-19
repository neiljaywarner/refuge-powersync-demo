import 'package:flutter_test/flutter_test.dart';

const _accountSheetActions = {'Pause account', 'Delete my account'};

/// Usage: I tap {string} text
Future<void> iTapText(WidgetTester tester, String text) async {
  if (_accountSheetActions.contains(text) &&
      find.text(text).evaluate().isEmpty) {
    final settings = find.text('Account settings');
    await tester.ensureVisible(settings.first);
    await tester.pump();
    await tester.tap(settings.first);
    await tester.pumpAndSettle();
  }
  final target = find.text(text);
  await tester.ensureVisible(target.first);
  await tester.pump();
  await tester.tap(target.first);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
  if (text == 'Pause account' &&
      find.text('Pause this account').evaluate().isNotEmpty) {
    await tester.tap(find.text('Pause this account'));
    await tester.pumpAndSettle();
  }
}
