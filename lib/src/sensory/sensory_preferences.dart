import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

/// Multiplies each [TextScaler.scale] result so OS nonlinear scaling is kept.
@immutable
final class AppFontTextScaler extends TextScaler {
  /// Wraps [system] and applies [multiplier] per font size.
  const AppFontTextScaler(this._system, this._multiplier);

  final TextScaler _system;
  final double _multiplier;

  @override
  double scale(double fontSize) => _system.scale(fontSize) * _multiplier;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => _system.textScaleFactor * _multiplier;

  @override
  TextScaler clamp({
    double minScaleFactor = 0,
    double maxScaleFactor = double.infinity,
  }) {
    final safeMultiplier = _multiplier == 0 ? 1.0 : _multiplier;
    return AppFontTextScaler(
      _system.clamp(
        minScaleFactor: minScaleFactor / safeMultiplier,
        maxScaleFactor: maxScaleFactor / safeMultiplier,
      ),
      _multiplier,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AppFontTextScaler &&
      other._system == _system &&
      other._multiplier == _multiplier;

  @override
  int get hashCode => Object.hash(_system, _multiplier);
}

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

/// Serializes JSON preference writes so the newest update always wins on disk.
final class _JsonPreferenceStore {
  _JsonPreferenceStore(this._file, {this.beforePersist});

  final File _file;
  final Future<void> Function()? beforePersist;
  Map<String, String>? _cache;
  Future<void> _writeChain = Future<void>.value();
  int _saveGeneration = 0;

  static const _modeKey = 'sensory_mode';
  static const _scaleKey = 'font_scale';

  Future<Map<String, String>> _readMap() async {
    final cached = _cache;
    if (cached != null) return Map<String, String>.from(cached);
    if (!await _file.exists()) return {};
    try {
      final raw = await _file.readAsString();
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      return decoded.map((key, value) => MapEntry(key, '$value'));
    } on FormatException {
      return {};
    }
  }

  Future<void> _persistMap(Map<String, String> map, int generation) async {
    await beforePersist?.call();
    _cache = Map<String, String>.from(map);
    await _file.parent.create(recursive: true);
    await _file.writeAsString(jsonEncode(map));
    if (generation != _saveGeneration) {
      final latest = _cache;
      if (latest != null) {
        await _file.writeAsString(jsonEncode(latest));
      }
    }
  }

  Future<void> _enqueue(void Function(Map<String, String> map) mutate) {
    final generation = ++_saveGeneration;
    final next = _writeChain.then((_) async {
      final map = await _readMap();
      mutate(map);
      await _persistMap(map, generation);
    });
    _writeChain = next.catchError((_) {});
    return next;
  }

  Future<SensoryMode?> readMode() async {
    final name = (await _readMap())[_modeKey];
    if (name == null) return null;
    return SensoryMode.fromName(name);
  }

  Future<FontScale?> readFontScale() async {
    final name = (await _readMap())[_scaleKey];
    if (name == null) return null;
    return FontScale.values.asNameMap()[name];
  }

  Future<void> writeMode(SensoryMode mode) =>
      _enqueue((map) => map[_modeKey] = mode.name);

  Future<void> writeFontScale(FontScale scale) =>
      _enqueue((map) => map[_scaleKey] = scale.name);
}

/// JSON file persistence for sensory choices (survives process restart).
final class FileSensoryPersistence implements SensoryPersistence {
  /// Creates a store at [file].
  FileSensoryPersistence(
    this._file, {
    @visibleForTesting Future<void> Function()? beforePersist,
  }) : _store = _JsonPreferenceStore(_file, beforePersist: beforePersist);

  final File _file;
  final _JsonPreferenceStore _store;

  @visibleForTesting
  File get file => _file;

  @override
  Future<FontScale?> readFontScale() => _store.readFontScale();

  @override
  Future<SensoryMode?> readMode() => _store.readMode();

  @override
  Future<void> writeFontScale(FontScale scale) => _store.writeFontScale(scale);

  @override
  Future<void> writeMode(SensoryMode mode) => _store.writeMode(mode);
}

/// Default on-disk location for the MIT demo sensory prefs file.
File defaultSensoryPrefsFile() {
  if (kIsWeb) {
    return File('');
  }
  final home =
      Platform.environment['HOME'] ?? Platform.environment['USERPROFILE'];
  final base = home ?? Directory.systemTemp.path;
  return File(
    '$base${Platform.pathSeparator}.refuge_powersync_demo'
    '${Platform.pathSeparator}sensory_prefs.json',
  );
}

final sensoryPersistenceProvider = Provider<SensoryPersistence>((ref) {
  if (kIsWeb) {
    return InMemorySensoryPersistence();
  }
  return FileSensoryPersistence(defaultSensoryPrefsFile());
});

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

/// Bumped when the member changes sensory mode before bootstrap settles.
final sensoryUserModeMutationGenerationProvider = StateProvider<int>(
  (ref) => 0,
);

/// Bumped when the member changes font scale before bootstrap settles.
final sensoryUserFontScaleMutationGenerationProvider = StateProvider<int>(
  (ref) => 0,
);

/// Records a sensory mode change bootstrap must not overwrite.
void recordSensoryModeMutation(WidgetRef ref) {
  ref
      .read(sensoryUserModeMutationGenerationProvider.notifier)
      .update((v) => v + 1);
}

/// Records a font-scale change bootstrap must not overwrite.
void recordSensoryFontScaleMutation(WidgetRef ref) {
  ref
      .read(sensoryUserFontScaleMutationGenerationProvider.notifier)
      .update((v) => v + 1);
}

/// Loads persisted sensory values once per app start.
final sensoryBootstrapProvider = FutureProvider<void>((ref) async {
  final modeLoadGeneration = ref.read(
    sensoryUserModeMutationGenerationProvider,
  );
  final scaleLoadGeneration = ref.read(
    sensoryUserFontScaleMutationGenerationProvider,
  );
  final store = ref.read(sensoryPersistenceProvider);
  final mode = await store.readMode();
  if (mode != null &&
      modeLoadGeneration ==
          ref.read(sensoryUserModeMutationGenerationProvider)) {
    ref.read(sensoryModeProvider.notifier).state = mode;
  }
  final scale = await store.readFontScale();
  if (scale != null &&
      scaleLoadGeneration ==
          ref.read(sensoryUserFontScaleMutationGenerationProvider)) {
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
