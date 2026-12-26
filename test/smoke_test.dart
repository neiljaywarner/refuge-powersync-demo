import 'dart:convert';
import 'dart:io';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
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
    expect(find.text('Belong'), findsOneWidget);
    expect(find.text('Welcome to Belong'), findsOneWidget);
    expect(find.text('Harbor Circle'), findsNothing);
    expect(find.text('Reflections'), findsOneWidget);
    expect(find.byType(LiveSyncStatusChip), findsOneWidget);
    expect(find.byType(SanctuarySpaceHeader), findsOneWidget);
  });

  test('web metadata uses Belong branding and a cream splash', () {
    final index = File('web/index.html').readAsStringSync();
    final manifest = File('web/manifest.json').readAsStringSync();
    expect(index, contains('<title>Belong on the Spectrum</title>'));
    expect(index, contains('apple-mobile-web-app-title" content="Belong"'));
    expect(index, contains('theme-color" content="#F2EEE2"'));
    expect(index, contains('background: #F2EEE2'));
    expect(index, isNot(contains('Text &amp; Context Study Group')));
    expect(manifest, contains('"short_name": "Belong"'));
    expect(manifest, contains('"#F2EEE2"'));
  });

  testWidgets('stakeholder demo hides reviewer chrome by default', (
    tester,
  ) async {
    debugDevChromeForTests = false;
    addTearDown(() => debugDevChromeForTests = true);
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
    expect(find.text('belong · dev'), findsNothing);
    expect(find.byType(LiveSyncStatusChip), findsNothing);
    expect(find.text('Sync inspector'), findsNothing);
    expect(find.text('Send the same note twice'), findsNothing);
    expect(find.bySemanticsIdentifier('persona_maya'), findsNothing);
    expect(find.text('Pause account'), findsNothing);
    expect(find.text('Delete my account'), findsNothing);
    expect(find.text('Account settings'), findsOneWidget);
    expect(
      find.text('Notes stay on this device until the gateway accepts them.'),
      findsNothing,
    );
  });

  testWidgets('home keeps space filters reachable to assistive tech', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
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
      expect(find.bySemanticsIdentifier('spaces_tab'), findsOneWidget);
      expect(find.bySemanticsIdentifier('spaces_filter_all'), findsOneWidget);
      expect(find.bySemanticsIdentifier('space_tile_notes'), findsOneWidget);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('messages inbox stays scoped to the active persona', (
    tester,
  ) async {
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
    final container = ProviderScope.containerOf(
      tester.element(find.byType(RefugePowerSyncDemoApp)),
    );
    final session = container.read(demoSessionProvider);
    container.read(demoSessionProvider.notifier).state = session.copyWith(
      messages: const [
        DirectNote(
          id: 'dm-jordan',
          senderId: 'jordan',
          recipientId: 'maya',
          body: 'Checking in before Sunday gathering.',
        ),
      ],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('bottom_nav_tab_messages')));
    await tester.pumpAndSettle();
    expect(find.text('Checking in before Sunday gathering.'), findsOneWidget);

    await tester.tap(find.text('Alex'));
    await tester.pumpAndSettle();
    expect(find.text('Checking in before Sunday gathering.'), findsNothing);
    expect(find.text('No messages yet'), findsOneWidget);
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
