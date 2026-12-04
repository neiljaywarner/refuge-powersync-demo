import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../tool/ci_guard.dart';

void main() {
  testWidgets('shell renders the shared sanctuary header', (tester) async {
    await tester.pumpWidget(const RefugePowerSyncDemoApp());
    expect(find.text('Text & Context Study Group'), findsOneWidget);
    expect(find.text('Sanctuary'), findsOneWidget);
    expect(find.byType(LiveSyncStatusChip), findsOneWidget);
    expect(find.byType(SanctuarySpaceHeader), findsOneWidget);
  });

  test(
    'privacy guard accepts this repo and rejects a secret fixture',
    () async {
      final repoFindings = await scanWorkspace(_repoFromScript());
      expect(repoFindings, isEmpty);

      final fixture = await Directory.systemTemp.createTemp(
        'ci_guard_fixture_',
      );
      try {
        final secret = File('${fixture.path}/notes.txt');
        await secret.writeAsString('${'gh'}p_not_a_real_token\n');
        final findings = await scanWorkspace(fixture);
        expect(findings.map((f) => f.rule), contains('token-prefix'));
      } finally {
        await fixture.delete(recursive: true);
      }
    },
  );
}

Directory _repoFromScript() {
  return Directory.current;
}
