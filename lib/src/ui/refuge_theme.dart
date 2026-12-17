// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:refuge_ui/refuge_ui.dart';

import '../sensory/sensory_preferences.dart';

/// Spacing and corner tokens. Screens read these instead of raw numbers.
class RefugeMetrics extends ThemeExtension<RefugeMetrics> {
  /// Creates the metrics for one theme.
  const RefugeMetrics({
    required this.pad,
    required this.gap,
    required this.radius,
  });

  /// Calm sage metrics.
  static const sage = RefugeMetrics(pad: 16, gap: 12, radius: 16);

  /// High-contrast metrics. Corners stay square.
  static const contrast = RefugeMetrics(pad: 8, gap: 8, radius: 0);

  /// Page inset.
  final double pad;

  /// Space between sections.
  final double gap;

  /// Corner radius.
  final double radius;

  /// Inset for a page.
  EdgeInsets get pagePadding => EdgeInsets.all(pad);

  /// Inset that nests a reply under its note.
  EdgeInsets get nestedPadding => EdgeInsets.only(left: pad);

  /// Trailing space for the sync chip.
  EdgeInsets get chipPadding => EdgeInsets.only(right: gap);

  /// Vertical gap between sections.
  SizedBox get gapBox => SizedBox(height: gap);

  /// Corner used by cards the screen builds itself.
  BorderRadius get corner => BorderRadius.circular(radius);

  /// Metrics on [context].
  static RefugeMetrics of(BuildContext context) {
    final metrics = Theme.of(context).extension<RefugeMetrics>();
    if (metrics == null) {
      throw StateError('RefugeMetrics is missing from the theme');
    }
    return metrics;
  }

  @override
  RefugeMetrics copyWith({double? pad, double? gap, double? radius}) =>
      RefugeMetrics(
        pad: pad ?? this.pad,
        gap: gap ?? this.gap,
        radius: radius ?? this.radius,
      );

  @override
  RefugeMetrics lerp(ThemeExtension<RefugeMetrics>? other, double t) {
    if (other is! RefugeMetrics) return this;
    return RefugeMetrics(
      pad: pad + (other.pad - pad) * t,
      gap: gap + (other.gap - gap) * t,
      radius: radius + (other.radius - radius) * t,
    );
  }
}

RefugeMetrics metricsForSensoryMode(SensoryMode mode) =>
    mode == SensoryMode.contrast ? RefugeMetrics.contrast : RefugeMetrics.sage;

@visibleForTesting
Color contrastingOnPrimary(Color primary) {
  final lum = primary.computeLuminance();
  final whiteContrast = 1.05 / (lum + 0.05);
  final blackContrast = (lum + 0.05) / 0.05;
  return whiteContrast > blackContrast
      ? const Color(0xFFFFFFFF)
      : const Color(0xFF000000);
}

ThemeData _applyTenantPalette(
  ThemeData base,
  SensoryMode mode,
  TenantThemePalette palette,
) {
  if (mode != SensoryMode.sage || base.brightness != Brightness.light) {
    return base;
  }
  final tenantScheme = ColorScheme.fromSeed(
    seedColor: palette.sagePrimary,
    brightness: Brightness.light,
    surface: base.colorScheme.surface,
  );
  final onPrimary = contrastingOnPrimary(palette.sagePrimary);
  return base.copyWith(
    colorScheme: base.colorScheme.copyWith(
      primary: palette.sagePrimary,
      onPrimary: onPrimary,
      primaryContainer: tenantScheme.primaryContainer,
      onPrimaryContainer: tenantScheme.onPrimaryContainer,
      secondary: tenantScheme.secondary,
      onSecondary: tenantScheme.onSecondary,
      secondaryContainer: tenantScheme.secondaryContainer,
      onSecondaryContainer: tenantScheme.onSecondaryContainer,
      tertiary: tenantScheme.tertiary,
      onTertiary: tenantScheme.onTertiary,
    ),
  );
}

/// All four sensory modes and tenant palette hooks. Font scale uses [MediaQuery].
ThemeData refugeTheme(
  SensoryMode mode, {
  TenantThemePalette tenant = TenantThemePalette.demoDefault,
}) {
  final base = SensoryThemeData.getTheme(mode);
  final metrics = metricsForSensoryMode(mode);
  final withMetrics = base.copyWith(
    extensions: [...base.extensions.values, metrics],
  );
  return _applyTenantPalette(withMetrics, mode, tenant);
}
