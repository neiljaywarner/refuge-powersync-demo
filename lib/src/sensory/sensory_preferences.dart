import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show kIsWeb, visibleForTesting;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_ui/refuge_ui.dart';

import 'sensory_browser_storage.dart';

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

/// JSON key for persisted sensory mode names.
const sensoryPreferenceModeStorageKey = 'sensory_mode';

/// JSON key for persisted font scale names.
const sensoryPreferenceFontScaleStorageKey = 'font_scale';

/// JSON key for whether the OS text scaler is merged with [FontScale].
const sensoryPreferenceFollowSystemStorageKey = 'follow_system_text_scale';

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

  /// Stored system text-scaling policy. Null means the default (follow).
  Future<bool?> readFollowSystemTextScaler();

  /// Writes whether the OS text scaler is merged with the in-app scale.
  Future<void> writeFollowSystemTextScaler(bool follow);

  /// Storage keys included in the last successful serialized write.
  Set<String> get lastCommittedPreferenceKeys;
}

/// Ephemeral persistence for widget/BDD tests.
final class InMemorySensoryPersistence implements SensoryPersistence {
  SensoryMode? _mode;
  FontScale? _scale;
  bool? _followSystem;
  Set<String> _lastCommittedKeys = const {};

  @override
  Set<String> get lastCommittedPreferenceKeys => _lastCommittedKeys;

  @override
  Future<FontScale?> readFontScale() async => _scale;

  @override
  Future<bool?> readFollowSystemTextScaler() async => _followSystem;

  @override
  Future<SensoryMode?> readMode() async => _mode;

  @override
  Future<void> writeFontScale(FontScale scale) async {
    _scale = scale;
    _rememberCommittedKeys();
  }

  @override
  Future<void> writeFollowSystemTextScaler(bool follow) async {
    _followSystem = follow;
    _rememberCommittedKeys();
  }

  @override
  Future<void> writeMode(SensoryMode mode) async {
    _mode = mode;
    _rememberCommittedKeys();
  }

  void _rememberCommittedKeys() {
    _lastCommittedKeys = {
      if (_mode != null) sensoryPreferenceModeStorageKey,
      if (_scale != null) sensoryPreferenceFontScaleStorageKey,
      if (_followSystem != null) sensoryPreferenceFollowSystemStorageKey,
    };
  }
}

/// Writes [contents] via a sibling `.tmp` file, then atomically replaces [target].
@visibleForTesting
Future<void> writePreferenceFileAtomically(
  File target,
  String contents, {
  Future<void> Function(File tempFile)? onTempWritten,
}) async {
  await target.parent.create(recursive: true);
  final temp = File('${target.path}.tmp');
  try {
    await temp.writeAsString(contents, flush: true);
    await onTempWritten?.call(temp);
    await temp.rename(target.path);
  } on Object {
    if (await temp.exists()) {
      await temp.delete();
    }
    rethrow;
  }
}

/// Reads raw JSON from a preferences file, or null when the file is missing/unreadable.
@visibleForTesting
Future<String?> readSensoryPreferenceFileRaw(File file) async {
  try {
    if (!await file.exists()) return null;
    return await file.readAsString();
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

Map<String, String> decodePreferenceMap(String? raw) {
  if (raw == null || raw.isEmpty) return {};
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return {};
    return decoded.map((key, value) => MapEntry('$key', '$value'));
  } on FormatException {
    return {};
  }
}

/// Serializes JSON preference writes so the newest update always wins.
final class _JsonPreferenceStore {
  _JsonPreferenceStore({
    required Future<String?> Function() readRaw,
    required Future<void> Function(String encoded) writeRaw,
    this.beforePersist,
  }) : _readRaw = readRaw,
       _writeRaw = writeRaw;

  final Future<String?> Function() _readRaw;
  final Future<void> Function(String encoded) _writeRaw;
  final Future<void> Function()? beforePersist;
  Map<String, String>? _cache;
  Future<void> _writeChain = Future<void>.value();

  Set<String> lastCommittedPreferenceKeys = const {};

  Future<Map<String, String>> _readMap() async {
    final cached = _cache;
    if (cached != null) return Map<String, String>.from(cached);
    return _readPersistedMap();
  }

  Future<Map<String, String>> _readPersistedMap() async =>
      decodePreferenceMap(await _readRaw());

  Future<void> _persistMap(Map<String, String> map) async {
    await beforePersist?.call();
    _cache = Map<String, String>.from(map);
    lastCommittedPreferenceKeys = map.keys.toSet();
    await _writeRaw(jsonEncode(map));
  }

  Future<void> _enqueue(void Function(Map<String, String> map) mutate) {
    final next = _writeChain.then((_) async {
      final map = await _readPersistedMap();
      mutate(map);
      await _persistMap(map);
    });
    _writeChain = next.catchError((_) {});
    return next;
  }

  Future<SensoryMode?> readMode() async {
    final name = (await _readMap())[sensoryPreferenceModeStorageKey];
    if (name == null) return null;
    return SensoryMode.fromName(name);
  }

  Future<FontScale?> readFontScale() async {
    final name = (await _readMap())[sensoryPreferenceFontScaleStorageKey];
    if (name == null) return null;
    return FontScale.values.asNameMap()[name];
  }

  Future<void> writeMode(SensoryMode mode) =>
      _enqueue((map) => map[sensoryPreferenceModeStorageKey] = mode.name);

  Future<void> writeFontScale(FontScale scale) =>
      _enqueue((map) => map[sensoryPreferenceFontScaleStorageKey] = scale.name);

  Future<bool?> readFollowSystemTextScaler() async {
    final raw = (await _readMap())[sensoryPreferenceFollowSystemStorageKey];
    if (raw == 'true') return true;
    if (raw == 'false') return false;
    return null;
  }

  Future<void> writeFollowSystemTextScaler(bool follow) => _enqueue(
    (map) => map[sensoryPreferenceFollowSystemStorageKey] = follow
        ? 'true'
        : 'false',
  );
}

/// JSON file persistence for sensory choices (survives process restart).
final class FileSensoryPersistence implements SensoryPersistence {
  /// Creates a store at [file].
  FileSensoryPersistence(
    this._file, {
    @visibleForTesting Future<void> Function()? beforePersist,
    @visibleForTesting Future<void> Function(File tempFile)? onTempWritten,
  }) : _store = _JsonPreferenceStore(
         readRaw: () => readSensoryPreferenceFileRaw(_file),
         writeRaw: (encoded) => writePreferenceFileAtomically(
           _file,
           encoded,
           onTempWritten: onTempWritten,
         ),
         beforePersist: beforePersist,
       );

  final File _file;
  final _JsonPreferenceStore _store;

  @visibleForTesting
  File get file => _file;

  @override
  Set<String> get lastCommittedPreferenceKeys =>
      _store.lastCommittedPreferenceKeys;

  @override
  Future<FontScale?> readFontScale() => _store.readFontScale();

  @override
  Future<bool?> readFollowSystemTextScaler() =>
      _store.readFollowSystemTextScaler();

  @override
  Future<SensoryMode?> readMode() => _store.readMode();

  @override
  Future<void> writeFontScale(FontScale scale) => _store.writeFontScale(scale);

  @override
  Future<void> writeFollowSystemTextScaler(bool follow) =>
      _store.writeFollowSystemTextScaler(follow);

  @override
  Future<void> writeMode(SensoryMode mode) => _store.writeMode(mode);
}

/// Shared JSON store for tests and browser `localStorage`.
@visibleForTesting
final class JsonEncodedSensoryPersistence implements SensoryPersistence {
  /// Creates persistence backed by arbitrary JSON read/write hooks.
  JsonEncodedSensoryPersistence({
    required Future<String?> Function() readRaw,
    required Future<void> Function(String encoded) writeRaw,
    Future<void> Function()? beforePersist,
  }) : _store = _JsonPreferenceStore(
         readRaw: readRaw,
         writeRaw: writeRaw,
         beforePersist: beforePersist,
       );

  final _JsonPreferenceStore _store;

  @override
  Set<String> get lastCommittedPreferenceKeys =>
      _store.lastCommittedPreferenceKeys;

  @override
  Future<FontScale?> readFontScale() => _store.readFontScale();

  @override
  Future<bool?> readFollowSystemTextScaler() =>
      _store.readFollowSystemTextScaler();

  @override
  Future<SensoryMode?> readMode() => _store.readMode();

  @override
  Future<void> writeFontScale(FontScale scale) => _store.writeFontScale(scale);

  @override
  Future<void> writeFollowSystemTextScaler(bool follow) =>
      _store.writeFollowSystemTextScaler(follow);

  @override
  Future<void> writeMode(SensoryMode mode) => _store.writeMode(mode);
}

/// Browser `localStorage` persistence for the MIT demo on web builds.
final class WebSensoryPersistence implements SensoryPersistence {
  /// Creates browser-backed persistence with in-memory fallback reads.
  WebSensoryPersistence()
    : _store = _JsonPreferenceStore(
        readRaw: readSensoryBrowserJson,
        writeRaw: (encoded) async {
          final ok = await writeSensoryBrowserJson(encoded);
          if (!ok) {
            throw StateError('browser storage unavailable');
          }
        },
      );

  final _JsonPreferenceStore _store;

  @override
  Set<String> get lastCommittedPreferenceKeys =>
      _store.lastCommittedPreferenceKeys;

  @override
  Future<FontScale?> readFontScale() => _store.readFontScale();

  @override
  Future<bool?> readFollowSystemTextScaler() =>
      _store.readFollowSystemTextScaler();

  @override
  Future<SensoryMode?> readMode() => _store.readMode();

  @override
  Future<void> writeFontScale(FontScale scale) => _store.writeFontScale(scale);

  @override
  Future<void> writeFollowSystemTextScaler(bool follow) =>
      _store.writeFollowSystemTextScaler(follow);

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
    return WebSensoryPersistence();
  }
  return FileSensoryPersistence(defaultSensoryPrefsFile());
});

/// Which sensory preference failed to persist.
enum SensoryPersistField { mode, fontScale }

/// Unsaved preference state shown in the sensory drawer.
@immutable
final class SensorySaveError {
  /// Creates an error banner for [field].
  const SensorySaveError({required this.field, required this.message});

  /// Preference field that did not persist.
  final SensoryPersistField field;

  /// Member-facing explanation.
  final String message;
}

/// Active sensory preference save failure, if any.
final sensorySaveFailureProvider = StateProvider<SensorySaveError?>(
  (ref) => null,
);

Future<void> _reconcileSensorySaveFailure(
  ProviderContainer container,
  SensoryPersistence store,
) async {
  final failure = container.read(sensorySaveFailureProvider);
  if (failure == null) return;
  switch (failure.field) {
    case SensoryPersistField.mode:
      if (await store.readMode() == container.read(sensoryModeProvider)) {
        container.read(sensorySaveFailureProvider.notifier).state = null;
      }
    case SensoryPersistField.fontScale:
      if (await store.readFontScale() == container.read(fontScaleProvider) &&
          await store.readFollowSystemTextScaler() ==
              container.read(followSystemTextScalerProvider)) {
        container.read(sensorySaveFailureProvider.notifier).state = null;
      }
  }
}

Future<void> _persistSensoryPreferences(ProviderContainer container) async {
  final store = container.read(sensoryPersistenceProvider);
  final mode = container.read(sensoryModeProvider);
  final scale = container.read(fontScaleProvider);
  final modeMutationGeneration = container.read(
    sensoryUserModeMutationGenerationProvider,
  );
  final scaleMutationGeneration = container.read(
    sensoryUserFontScaleMutationGenerationProvider,
  );
  final writeMode =
      container.read(sensoryModeHydratedProvider) ||
      container.read(sensoryModeDirtyProvider);
  final writeScale =
      container.read(sensoryFontScaleHydratedProvider) ||
      container.read(sensoryFontScaleDirtyProvider);
  final writeFollow =
      writeScale ||
      container.read(sensoryFontScaleHydratedProvider) ||
      container.read(sensoryUserFollowSystemMutationGenerationProvider) > 0;
  Object? modeFailure;
  Object? scaleFailure;
  if (writeMode) {
    try {
      await store.writeMode(mode);
    } on Object catch (error) {
      modeFailure = error;
    }
  }
  if (writeScale) {
    try {
      await store.writeFontScale(scale);
    } on Object catch (error) {
      scaleFailure = error;
    }
  }
  if (writeFollow && scaleFailure == null) {
    try {
      await store.writeFollowSystemTextScaler(
        container.read(followSystemTextScalerProvider),
      );
    } on Object catch (error) {
      scaleFailure = error;
    }
  }
  if (scaleFailure != null) {
    container
        .read(sensorySaveFailureProvider.notifier)
        .state = const SensorySaveError(
      field: SensoryPersistField.fontScale,
      message: 'Could not save font scale. Check storage and try again.',
    );
    return;
  }
  if (modeFailure != null) {
    container
        .read(sensorySaveFailureProvider.notifier)
        .state = const SensorySaveError(
      field: SensoryPersistField.mode,
      message: 'Could not save theme. Check storage and try again.',
    );
    return;
  }
  if (writeMode &&
      container.read(sensoryUserModeMutationGenerationProvider) ==
          modeMutationGeneration) {
    container.read(sensoryModeDirtyProvider.notifier).state = false;
  }
  if (writeScale &&
      container.read(sensoryUserFontScaleMutationGenerationProvider) ==
          scaleMutationGeneration) {
    container.read(sensoryFontScaleDirtyProvider.notifier).state = false;
  }
  await _reconcileSensorySaveFailure(container, store);
}

/// Updates mode in memory and persists it, surfacing failures to the drawer.
Future<void> persistSensoryMode(BuildContext context, SensoryMode mode) =>
    persistSensoryModeForContainer(ProviderScope.containerOf(context), mode);

/// Container-backed mode persist for tests and post-await drawer safety.
@visibleForTesting
Future<void> persistSensoryModeForContainer(
  ProviderContainer container,
  SensoryMode mode,
) async {
  container
      .read(sensoryUserModeMutationGenerationProvider.notifier)
      .update((v) => v + 1);
  container.read(sensoryModeProvider.notifier).state = mode;
  container.read(sensoryModeDirtyProvider.notifier).state = true;
  await _persistSensoryPreferences(container);
}

/// Updates font scale in memory and persists it, surfacing failures to the drawer.
Future<void> persistSensoryFontScale(BuildContext context, FontScale scale) =>
    persistSensoryFontScaleForContainer(
      ProviderScope.containerOf(context),
      scale,
    );

/// Container-backed font-scale persist for tests and post-await drawer safety.
@visibleForTesting
Future<void> persistSensoryFontScaleForContainer(
  ProviderContainer container,
  FontScale scale,
) async {
  container
      .read(sensoryUserFontScaleMutationGenerationProvider.notifier)
      .update((v) => v + 1);
  container.read(fontScaleProvider.notifier).state = scale;
  container.read(followSystemTextScalerProvider.notifier).state = false;
  container
      .read(sensoryUserFollowSystemMutationGenerationProvider.notifier)
      .update((v) => v + 1);
  container.read(sensoryFontScaleDirtyProvider.notifier).state = true;
  await _persistSensoryPreferences(container);
}

/// Updates the system text-scaling policy and persists it with font scale.
Future<void> persistFollowSystemTextScaler(BuildContext context, bool follow) =>
    persistFollowSystemTextScalerForContainer(
      ProviderScope.containerOf(context),
      follow,
    );

/// Container-backed follow-system persist for tests and drawer safety.
@visibleForTesting
Future<void> persistFollowSystemTextScalerForContainer(
  ProviderContainer container,
  bool follow,
) async {
  container
      .read(sensoryUserFollowSystemMutationGenerationProvider.notifier)
      .update((v) => v + 1);
  container.read(followSystemTextScalerProvider.notifier).state = follow;
  await _persistSensoryPreferences(container);
}

/// Retries the latest in-memory preference after a save failure.
Future<void> retrySensorySave(BuildContext context) =>
    retrySensorySaveForContainer(ProviderScope.containerOf(context));

/// Container-backed retry for tests and post-await drawer safety.
@visibleForTesting
Future<void> retrySensorySaveForContainer(ProviderContainer container) async {
  if (container.read(sensorySaveFailureProvider) == null) return;
  await _persistSensoryPreferences(container);
}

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

/// Bumped when the member changes the system text-scaling policy.
final sensoryUserFollowSystemMutationGenerationProvider = StateProvider<int>(
  (ref) => 0,
);

/// True after bootstrap has finished reading mode from persistence.
final sensoryModeHydratedProvider = StateProvider<bool>((ref) => false);

/// True after bootstrap has finished reading font scale from persistence.
final sensoryFontScaleHydratedProvider = StateProvider<bool>((ref) => false);

/// True when the member changed mode and it may still need a disk write.
final sensoryModeDirtyProvider = StateProvider<bool>((ref) => false);

/// True when the member changed font scale and it may still need a disk write.
final sensoryFontScaleDirtyProvider = StateProvider<bool>((ref) => false);

/// Loads persisted sensory values once per app start.
final sensoryBootstrapProvider = FutureProvider<void>((ref) async {
  final modeLoadGeneration = ref.read(
    sensoryUserModeMutationGenerationProvider,
  );
  final scaleLoadGeneration = ref.read(
    sensoryUserFontScaleMutationGenerationProvider,
  );
  final followLoadGeneration = ref.read(
    sensoryUserFollowSystemMutationGenerationProvider,
  );
  final store = ref.read(sensoryPersistenceProvider);
  final mode = await store.readMode();
  ref.read(sensoryModeHydratedProvider.notifier).state = true;
  if (mode != null &&
      modeLoadGeneration ==
          ref.read(sensoryUserModeMutationGenerationProvider)) {
    ref.read(sensoryModeProvider.notifier).state = mode;
  }
  final scale = await store.readFontScale();
  final follow = await store.readFollowSystemTextScaler();
  ref.read(sensoryFontScaleHydratedProvider.notifier).state = true;
  if (scale != null &&
      scaleLoadGeneration ==
          ref.read(sensoryUserFontScaleMutationGenerationProvider)) {
    ref.read(fontScaleProvider.notifier).state = scale;
  }
  if (followLoadGeneration ==
      ref.read(sensoryUserFollowSystemMutationGenerationProvider)) {
    if (follow != null) {
      ref.read(followSystemTextScalerProvider.notifier).state = follow;
    } else if (scale != null &&
        scaleLoadGeneration ==
            ref.read(sensoryUserFontScaleMutationGenerationProvider)) {
      // Older stores saved a manual scale without the policy key.
      ref.read(followSystemTextScalerProvider.notifier).state = false;
    }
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
  ///
  /// [hasAudio] stays false until a real clip is attached, which keeps the
  /// empty placeholder from filling the viewport.
  const CalmMediaPost({super.key, this.hasAudio = false});

  /// Whether a real audio clip is attached to this post.
  final bool hasAudio;

  @override
  Widget build(BuildContext context) {
    if (!hasAudio) return const SizedBox.shrink();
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
      identifier: 'calm_media_still',
      label: 'Calm still image',
      hint: 'Shows a still image while reduced motion is on',
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.onSurface),
          ),
          child: Icon(Icons.landscape_outlined, color: scheme.onSurface),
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
      identifier: 'calm_media_motion',
      label: 'Calm animated preview',
      hint: 'Shows a looping calm preview',
      child: AspectRatio(
        aspectRatio: 16 / 9,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: scheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: scheme.onSurface),
          ),
          child: Center(
            child: Icon(Icons.play_circle_outline, color: scheme.onSurface),
          ),
        ),
      ),
    );
  }
}
