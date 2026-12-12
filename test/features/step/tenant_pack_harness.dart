import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

class PinnedTenantPack extends ActiveTenantPack {
  PinnedTenantPack(this.pack);

  final TenantPack pack;

  @override
  TenantPack build() => pack;
}

TenantPack readTenantPack(String slug) {
  final catalog =
      jsonDecode(File('tenants/packs.json').readAsStringSync())
          as Map<String, Object?>;
  final pack = catalog[slug];
  if (pack is! Map<String, Object?>) {
    throw StateError('missing pack $slug');
  }
  return TenantPack.fromJson(pack);
}

/// Pumps [RefugePowerSyncDemoApp] with a catalog [slug] and tenant seed applied.
Future<void> pumpTenantPackDemo(WidgetTester tester, String slug) async {
  final pack = readTenantPack(slug);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        tenantPackProvider.overrideWith(() => PinnedTenantPack(pack)),
        applyTenantSeedProvider.overrideWithValue(true),
        demoClockProvider.overrideWithValue(DateTime.utc(2026, 12, 6, 20, 31)),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  await tester.pumpAndSettle();
}
