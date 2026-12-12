import 'dart:convert';
import 'dart:io';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

class _PinnedTenantPack extends ActiveTenantPack {
  _PinnedTenantPack(this.pack);

  final TenantPack pack;

  @override
  TenantPack build() => pack;
}

Override tenantPackOverride(TenantPack pack) =>
    tenantPackProvider.overrideWith(() => _PinnedTenantPack(pack));

TenantPack readPack(String slug) {
  final catalog =
      jsonDecode(File('tenants/packs.json').readAsStringSync())
          as Map<String, Object?>;
  final pack = catalog[slug];
  if (pack is! Map<String, Object?>) {
    throw StateError('missing pack $slug');
  }
  return TenantPack.fromJson(pack);
}

Future<void> pumpTenantApp(WidgetTester tester, TenantPack pack) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tenantPackOverride(pack),
        applyTenantSeedProvider.overrideWithValue(true),
        demoClockProvider.overrideWithValue(DateTime.utc(2026, 12, 6, 20, 31)),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('whitelabel brand config (#102)', () {
    test('pack JSON lists every required copy key', () {
      for (final slug in ['belong', 'bema']) {
        final pack = readPack(slug);
        for (final key in requiredCopyKeys) {
          expect(pack.copy[key], isNotEmpty, reason: '$slug missing $key');
        }
      }
    });

    test('tenant isolation markers never bleed across packs', () {
      final belong = jsonEncode(readPack('belong').copy);
      final bema = jsonEncode(readPack('bema').copy);
      for (final marker in tenantIsolationMarkers['belong']!) {
        expect(bema, isNot(contains(marker)));
      }
      for (final marker in tenantIsolationMarkers['bema']!) {
        expect(belong, isNot(contains(marker)));
      }
    });

    testWidgets('Bema pack hides Belong markers and shows weekly card', (
      tester,
    ) async {
      await pumpTenantApp(tester, readPack('bema'));
      expect(find.text('Harbor Circle'), findsNothing);
      expect(find.text('fellowship'), findsNothing);
      expect(find.text('autism'), findsNothing);
      expect(find.text('sensory'), findsNothing);
      expect(find.text('Weekly Study Gathering'), findsOneWidget);
      expect(find.byKey(const Key('bottom_nav_tab_messages')), findsNothing);
    });

    testWidgets('Belong pack hides Bema seed strings', (tester) async {
      await pumpTenantApp(tester, readPack('belong'));
      expect(find.text('Weekly Study Gathering'), findsNothing);
      expect(find.text('Weekly Discussion'), findsNothing);
      expect(find.text('Harbor Circle'), findsWidgets);
    });

    testWidgets('preview override swaps tenant packs without code edits', (
      tester,
    ) async {
      await pumpTenantApp(tester, readPack('bema'));
      expect(find.text('Weekly Study Gathering'), findsOneWidget);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(MaterialApp)),
      );
      container.read(tenantPackProvider.notifier).show(readPack('belong'));
      await tester.pumpAndSettle();
      expect(find.text('Weekly Study Gathering'), findsNothing);
      expect(find.text('Harbor Circle'), findsWidgets);
    });
  });
}
