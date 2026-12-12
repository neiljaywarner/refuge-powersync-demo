// material_ui is not shipped in this Flutter SDK yet. The material library
// is the supported import until that package exists.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'src/sensory/sensory_preferences.dart';
import 'src/ui/demo_screen.dart';
import 'src/ui/refuge_theme.dart' show refugeTheme;

/// Public MIT demo shell.
///
/// The home is a [RefugeDemoScreen]. Color, type, spacing, and radius come
/// from [refugeTheme].
class RefugePowerSyncDemoApp extends HookConsumerWidget {
  /// Creates the demo application.
  const RefugePowerSyncDemoApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(sensoryBootstrapProvider);
    final mode = ref.watch(sensoryModeProvider);
    final fontScale = ref.watch(fontScaleProvider);
    final tenant = ref.watch(tenantPaletteProvider);
    final followSystem = ref.watch(followSystemTextScalerProvider);
    final reducedOverride = ref.watch(reducedMotionOverrideProvider);

    return MaterialApp(
      title: 'Text & Context Study Group',
      theme: refugeTheme(mode, tenant: tenant),
      builder: (context, child) {
        final mq = MediaQuery.of(context);
        final systemScaler = followSystem
            ? mq.textScaler
            : const TextScaler.linear(1);
        final mergedScaler = TextScaler.linear(
          systemScaler.scale(1) * fontScale.multiplier,
        );
        final disableMotion = reducedOverride ?? mq.disableAnimations;
        return MediaQuery(
          data: mq.copyWith(
            textScaler: mergedScaler,
            disableAnimations: disableMotion,
          ),
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const RefugeDemoScreen(),
    );
  }
}

void main() {
  runApp(const ProviderScope(child: RefugePowerSyncDemoApp()));
}
