// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/sensory/large_text_home.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_preferences.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

final _clock = DateTime.utc(2026, 12, 12, 10);

Widget _harness({
  SensoryMode mode = SensoryMode.sage,
  FontScale fontScale = FontScale.medium,
  TenantThemePalette? tenant,
  bool reducedMotion = false,
}) {
  return ProviderScope(
    overrides: [
      featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
      demoClockProvider.overrideWithValue(_clock),
      sensoryModeProvider.overrideWith((ref) => mode),
      fontScaleProvider.overrideWith((ref) => fontScale),
      tenantPaletteProvider.overrideWith(
        (ref) => tenant ?? TenantThemePalette.demoDefault,
      ),
      reducedMotionOverrideProvider.overrideWith((ref) => reducedMotion),
      sensoryPersistenceProvider.overrideWith(
        (ref) => InMemorySensoryPersistence(),
      ),
    ],
    child: const RefugePowerSyncDemoApp(),
  );
}

Future<void> _pumpDefault(WidgetTester tester) async {
  await tester.pumpWidget(_harness());
}

Future<void> _pumpSage(WidgetTester tester) async {
  await tester.pumpWidget(_harness(mode: SensoryMode.sage));
}

Future<void> _pumpAltTenant(WidgetTester tester) async {
  await tester.pumpWidget(
    _harness(mode: SensoryMode.sage, tenant: TenantThemePalette.altDemo),
  );
}

Future<void> _pumpReducedMotion(WidgetTester tester) async {
  await tester.pumpWidget(_harness(reducedMotion: true));
}

Future<void> _pumpLargestFont(WidgetTester tester) async {
  await tester.pumpWidget(_harness(fontScale: FontScale.largest));
  await tester.pumpAndSettle();
  final context = tester.element(find.byType(MaterialApp));
  expect(
    ProviderScope.containerOf(context).read(fontScaleProvider),
    FontScale.largest,
  );
}

ThemeData _activeTheme(WidgetTester tester) =>
    tester.widget<MaterialApp>(find.byType(MaterialApp)).theme!;

void main() {
  test('FileSensoryPersistence survives a re-open', () async {
    final file = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}sensory_test_'
      '${DateTime.now().microsecondsSinceEpoch}.json',
    );
    addTearDown(() async {
      if (await file.exists()) await file.delete();
    });
    final store = FileSensoryPersistence(file);
    await store.writeMode(SensoryMode.charcoal);
    await store.writeFontScale(FontScale.large);
    final reopened = FileSensoryPersistence(file);
    expect(await reopened.readMode(), SensoryMode.charcoal);
    expect(await reopened.readFontScale(), FontScale.large);
  });

  group('Sensory theme modes', () {
    testWidgets('Sage mode paints from theme tokens', (tester) async {
      await _pumpDefault(tester);
      await _pumpSage(tester);
      await tester.pumpAndSettle();
      expect(
        _activeTheme(tester).scaffoldBackgroundColor,
        refugeTheme(SensoryMode.sage).scaffoldBackgroundColor,
      );
      expect(SensoryLayoutGuard.demoScreenSource, isNot(contains('Color(')));
    });

    testWidgets('Tenant palette overrides mode colors', (tester) async {
      await _pumpAltTenant(tester);
      await tester.pumpAndSettle();
      expect(
        _activeTheme(tester).colorScheme.primary,
        TenantThemePalette.altDemo.sagePrimary,
      );
    });

    testWidgets('Reduced motion hides the empty calm media frame', (
      tester,
    ) async {
      await _pumpReducedMotion(tester);
      await tester.pumpAndSettle();
      expect(find.byType(CalmMediaPost), findsOneWidget);
      expect(find.text('Calm media'), findsNothing);
      expect(find.byKey(const Key('calm_media_still')), findsNothing);
      expect(find.byKey(const Key('calm_media_motion')), findsNothing);
    });
  });

  group('Large text accessibility layout', () {
    testWidgets(
      'Largest font scale uses the large-text home layout without overflow',
      (tester) async {
        await _pumpLargestFont(tester);
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        await tester.pumpAndSettle();
        expect(find.byKey(LargeTextHomeLayout.layoutKey), findsOneWidget);
        await tester.pump();
        expect(tester.takeException(), isNull);
      },
    );
  });
}
