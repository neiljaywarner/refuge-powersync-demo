// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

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

/// Sage and high contrast, with [RefugeMetrics] attached.
ThemeData refugeTheme(SensoryMode mode) {
  final base = SensoryThemeData.getTheme(mode);
  final metrics = mode == SensoryMode.contrast
      ? RefugeMetrics.contrast
      : RefugeMetrics.sage;
  return base.copyWith(extensions: [...base.extensions.values, metrics]);
}

/// Active sensory mode. Sage until the screen swaps it.
final sensoryModeProvider = StateProvider<SensoryMode>(
  (ref) => SensoryMode.sage,
);
