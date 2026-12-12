import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

/// App-chosen text size steps (merged with the OS scaler when enabled).
enum FontScale {
  /// Default reading size.
  small(1),

  /// Slightly larger body copy.
  medium(1.1),

  /// Accessibility-friendly bump.
  large(1.25),

  /// Largest preset; triggers the alternate home layout.
  largest(1.4);

  const FontScale(this.multiplier);

  /// Multiplier applied on top of the system text scaler.
  final double multiplier;
}

/// Tenant-neutral palette hooks for white-label demos.
class TenantThemePalette {
  /// Creates palette overrides for one tenant pack.
  const TenantThemePalette({required this.sagePrimary, required this.label});

  /// Default demo tenant colors (Forgejo template pack stand-in).
  static const demoDefault = TenantThemePalette(
    sagePrimary: Color(0xFF4A7C59),
    label: 'demo_default',
  );

  /// Alternate tenant used in tests to prove token wiring.
  static const altDemo = TenantThemePalette(
    sagePrimary: Color(0xFF2F6B8F),
    label: 'alt_demo',
  );

  /// Primary accent when [SensoryMode.sage] is active.
  final Color sagePrimary;

  /// Stable id for persistence/logging.
  final String label;
}

/// Persists sensory choices across reloads (in-memory in tests).
abstract interface class SensoryPersistence {
  /// Stored sensory mode name.
  Future<SensoryMode?> readMode();

  /// Writes [mode] by enum name.
  Future<void> writeMode(SensoryMode mode);

  /// Stored [FontScale] name.
  Future<FontScale?> readFontScale();

  /// Writes [scale] by enum name.
  Future<void> writeFontScale(FontScale scale);
}

/// Ephemeral persistence for widget/BDD tests.
final class InMemorySensoryPersistence implements SensoryPersistence {
  SensoryMode? _mode;
  FontScale? _scale;

  @override
  Future<FontScale?> readFontScale() async => _scale;

  @override
  Future<SensoryMode?> readMode() async => _mode;

  @override
  Future<void> writeFontScale(FontScale scale) async => _scale = scale;

  @override
  Future<void> writeMode(SensoryMode mode) async => _mode = mode;
}

/// Local session persistence for the MIT demo shell.
final class LocalSensoryPersistence implements SensoryPersistence {
  SensoryMode? _mode;
  FontScale? _scale;

  @override
  Future<FontScale?> readFontScale() async => _scale;

  @override
  Future<SensoryMode?> readMode() async => _mode;

  @override
  Future<void> writeFontScale(FontScale scale) async => _scale = scale;

  @override
  Future<void> writeMode(SensoryMode mode) async => _mode = mode;
}

final sensoryPersistenceProvider = Provider<SensoryPersistence>(
  (ref) => LocalSensoryPersistence(),
);

/// Active sensory mode. Sage until the member picks another preset.
final sensoryModeProvider = StateProvider<SensoryMode>(
  (ref) => SensoryMode.sage,
);

final fontScaleProvider = StateProvider<FontScale>((ref) => FontScale.medium);

final tenantPaletteProvider = StateProvider<TenantThemePalette>(
  (ref) => TenantThemePalette.demoDefault,
);

/// When true, merges [MediaQuery.textScaler] from the platform.
final followSystemTextScalerProvider = StateProvider<bool>((ref) => true);

/// Test override for reduced motion without flipping platform flags.
final reducedMotionOverrideProvider = StateProvider<bool?>((ref) => null);

/// Optional calm soundscape toggle (contract only — no audio assets here).
final soundscapeEnabledProvider = StateProvider<bool>((ref) => false);

/// Loads persisted sensory values once per app start.
final sensoryBootstrapProvider = FutureProvider<void>((ref) async {
  final store = ref.read(sensoryPersistenceProvider);
  final mode = await store.readMode();
  final scale = await store.readFontScale();
  if (mode != null) {
    ref.read(sensoryModeProvider.notifier).state = mode;
  }
  if (scale != null) {
    ref.read(fontScaleProvider.notifier).state = scale;
  }
});

/// Guards regression tests that demo screens avoid inline paint.
abstract final class SensoryLayoutGuard {
  /// `demo_screen.dart` source for static checks.
  static final String demoScreenSource = File(
    'lib/src/ui/demo_screen.dart',
  ).readAsStringSync();
}

/// Calm media frame that respects reduced motion with a still image.
class CalmMediaPost extends StatelessWidget {
  /// Creates a calm media card.
  const CalmMediaPost({super.key});

  @override
  Widget build(BuildContext context) {
    final disableMotion = MediaQuery.disableAnimationsOf(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('Calm media', style: Theme.of(context).textTheme.titleSmall),
            const SizedBox(height: 8),
            if (disableMotion)
              const _CalmStillFrame(key: Key('calm_media_still'))
            else
              const _CalmMotionFrame(key: Key('calm_media_motion')),
          ],
        ),
      ),
    );
  }
}

class _CalmStillFrame extends StatelessWidget {
  const _CalmStillFrame({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Calm still image',
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.primaryContainer,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            Icons.landscape_outlined,
            color: scheme.onPrimaryContainer,
          ),
        ),
      ),
    );
  }
}

class _CalmMotionFrame extends StatelessWidget {
  const _CalmMotionFrame({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      label: 'Calm animated preview',
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [scheme.primary, scheme.secondary],
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: const Center(child: Icon(Icons.play_circle_outline)),
        ),
      ),
    );
  }
}
