import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';

import 'features/step/tenant_pack_harness.dart';

void main() {
  group('whitelabel brand config (#102) pack audit', () {
    test('pack JSON lists every required copy key', () {
      for (final slug in ['belong', 'bema']) {
        final pack = readTenantPack(slug);
        for (final key in requiredCopyKeys) {
          expect(pack.copy[key], isNotEmpty, reason: '$slug missing $key');
        }
      }
    });

    test('tenant isolation markers never bleed across packs', () {
      final belong = jsonEncode(readTenantPack('belong').copy);
      final bema = jsonEncode(readTenantPack('bema').copy);
      for (final marker in tenantIsolationMarkers['belong']!) {
        expect(bema, isNot(contains(marker)));
      }
      for (final marker in tenantIsolationMarkers['bema']!) {
        expect(belong, isNot(contains(marker)));
      }
    });
  });
}
