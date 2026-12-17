// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_preferences.dart';
import 'package:refuge_powersync_demo/src/ui/refuge_theme.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  test('RefugeMetrics exposes sage and contrast presets and helpers', () {
    expect(RefugeMetrics.sage.pagePadding, const EdgeInsets.all(16));
    expect(RefugeMetrics.sage.nestedPadding, const EdgeInsets.only(left: 16));
    expect(RefugeMetrics.sage.chipPadding, const EdgeInsets.only(right: 12));
    expect(RefugeMetrics.sage.gapBox.height, 12);
    expect(RefugeMetrics.sage.corner, BorderRadius.circular(16));

    expect(RefugeMetrics.contrast.radius, 0);
    expect(RefugeMetrics.contrast.corner, BorderRadius.zero);

    final copied = RefugeMetrics.sage.copyWith(gap: 20);
    expect(copied.pad, 16);
    expect(copied.gap, 20);

    final mid = RefugeMetrics.sage.lerp(RefugeMetrics.contrast, 0.5);
    expect(mid.pad, 12);
    expect(mid.gap, 10);
    expect(mid.radius, 8);
  });

  test('tenant light primary uses dark onPrimary ink', () {
    const lightPrimary = Color(0xFFF1F8E9);
    final theme = refugeTheme(
      SensoryMode.sage,
      tenant: const TenantThemePalette(
        sagePrimary: lightPrimary,
        label: 'light_tenant',
      ),
    );
    expect(theme.colorScheme.primary, lightPrimary);
    expect(theme.colorScheme.onPrimary, contrastingOnPrimary(lightPrimary));
    expect(
      ThemeData.estimateBrightnessForColor(theme.colorScheme.onPrimary),
      isNot(ThemeData.estimateBrightnessForColor(lightPrimary)),
    );
  });

  test('tenant palette applies only in sage mode on light themes', () {
    final cleanBase = refugeTheme(SensoryMode.clean);
    final cleanTenant = refugeTheme(
      SensoryMode.clean,
      tenant: TenantThemePalette.altDemo,
    );
    expect(cleanTenant.colorScheme.primary, cleanBase.colorScheme.primary);

    final sageTenant = refugeTheme(
      SensoryMode.sage,
      tenant: TenantThemePalette.altDemo,
    );
    expect(
      sageTenant.colorScheme.primary,
      TenantThemePalette.altDemo.sagePrimary,
    );
    expect(
      sageTenant.colorScheme.primaryContainer,
      isNot(sageTenant.colorScheme.primary),
    );
  });

  test('AppFontTextScaler keeps nonlinear system scaling', () {
    const system = TextScaler.linear(2);
    const scaled = AppFontTextScaler(system, 1.25);
    expect(scaled.scale(16), system.scale(16) * 1.25);
    expect(scaled.clamp(maxScaleFactor: 2).scale(16), closeTo(32, 0.001));
  });

  test('refugeTheme attaches matching RefugeMetrics extension', () {
    final sage = refugeTheme(SensoryMode.sage);
    expect(sage.extension<RefugeMetrics>(), isNotNull);
    expect(sage.extension<RefugeMetrics>()!.radius, 16);

    final contrast = refugeTheme(SensoryMode.contrast);
    expect(contrast.extension<RefugeMetrics>()!.radius, 0);
  });

  testWidgets('RefugeMetrics.of resolves metrics or throws when missing', (
    tester,
  ) async {
    RefugeMetrics? resolved;
    await tester.pumpWidget(
      MaterialApp(
        theme: refugeTheme(SensoryMode.sage),
        home: Builder(
          builder: (context) {
            resolved = RefugeMetrics.of(context);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
    expect(resolved?.pad, 16);

    await tester.pumpWidget(
      MaterialApp(
        key: const ValueKey('no-metrics'),
        home: Builder(
          builder: (context) {
            expect(() => RefugeMetrics.of(context), throwsStateError);
            return const SizedBox.shrink();
          },
        ),
      ),
    );
  });
}
