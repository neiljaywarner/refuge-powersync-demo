import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../tool/ci_guard.dart';

class _PinnedBundledTenantPack extends ActiveBundledTenantPack {
  _PinnedBundledTenantPack(this.pack);

  final BundledTenantPack pack;

  @override
  BundledTenantPack build() => pack;
}

BundledTenantPack _readBelongPack() {
  final catalog =
      jsonDecode(File('tenants/packs.json').readAsStringSync())
          as Map<String, Object?>;
  return BundledTenantPack.fromJson(catalog['belong']! as Map<String, Object?>);
}

void main() {
  testWidgets('shell renders the shared space header', (tester) async {
    final pack = _readBelongPack();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          bundledTenantPackProvider.overrideWith(
            () => _PinnedBundledTenantPack(pack),
          ),
          demoSignedInProvider.overrideWithValue(true),
        ],
        child: const RefugePowerSyncDemoApp(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Harbor Circle'), findsOneWidget);
    expect(find.text('Reflections'), findsOneWidget);
    expect(find.byType(LiveSyncStatusChip), findsOneWidget);
    expect(find.byType(SanctuarySpaceHeader), findsOneWidget);
  });

  test(
    'privacy guard accepts this repo and rejects a secret fixture',
    () async {
      final repoFindings = await scanTracked(_repoFromScript());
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
