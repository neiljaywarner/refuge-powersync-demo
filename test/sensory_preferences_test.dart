import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_preferences.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  group('decodePreferenceMap', () {
    test('returns empty map for non-map JSON values', () {
      expect(decodePreferenceMap('[]'), isEmpty);
      expect(decodePreferenceMap('"oops"'), isEmpty);
      expect(decodePreferenceMap('null'), isEmpty);
    });
  });

  group('AppFontTextScaler clamp', () {
    test('caps effective scale when system is 2.0 and multiplier is 1.4', () {
      const bodySize = 13.4;
      const system = TextScaler.linear(2);
      const merged = AppFontTextScaler(system, 1.4);
      final capped = merged.clamp(maxScaleFactor: 2);
      expect(merged.scale(bodySize), bodySize * 2 * 1.4);
      expect(capped.scale(bodySize), closeTo(26.8, 0.001));
    });

    test('respects minimum effective scale factor', () {
      const bodySize = 16.0;
      const system = TextScaler.linear(0.5);
      const merged = AppFontTextScaler(system, 1.25);
      final capped = merged.clamp(minScaleFactor: 1);
      expect(capped.scale(bodySize), closeTo(bodySize, 0.001));
    });
  });

  group('FileSensoryPersistence', () {
    Future<File> tempFile() async {
      return File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}sensory_prefs_'
        '${DateTime.now().microsecondsSinceEpoch}.json',
      );
    }

    test('serialized writes keep the last enqueued mode', () async {
      final file = await tempFile();
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      final store = FileSensoryPersistence(file);
      await Future.wait([
        store.writeMode(SensoryMode.clean),
        store.writeMode(SensoryMode.contrast),
        store.writeMode(SensoryMode.charcoal),
      ]);
      expect(await store.readMode(), SensoryMode.charcoal);
    });

    test('subsequent write persists after a failed write', () async {
      final file = await tempFile();
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      var persistCalls = 0;
      final store = FileSensoryPersistence(
        file,
        beforePersist: () async {
          persistCalls++;
          if (persistCalls == 1) {
            throw StateError('simulated persist failure');
          }
        },
      );
      await expectLater(
        store.writeMode(SensoryMode.sage),
        throwsA(isA<StateError>()),
      );
      await store.writeMode(SensoryMode.clean);
      expect(await store.readMode(), SensoryMode.clean);
    });

    test('writes atomically via a temp file', () async {
      final file = await tempFile();
      addTearDown(() async {
        if (await file.exists()) await file.delete();
        final tmp = File('${file.path}.tmp');
        if (await tmp.exists()) await tmp.delete();
      });
      await file.writeAsString('{"sensory_mode":"sage"}');
      final store = FileSensoryPersistence(
        file,
        onTempWritten: (temp) async {
          expect(await file.readAsString(), '{"sensory_mode":"sage"}');
          expect(await temp.readAsString(), contains('contrast'));
        },
      );
      await store.writeMode(SensoryMode.contrast);
      expect(File('${file.path}.tmp').existsSync(), isFalse);
      expect(await store.readMode(), SensoryMode.contrast);
    });

    test('treats an unreadable preferences path as missing', () async {
      final dir = await Directory.systemTemp.createTemp('sensory_prefs_dir_');
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = FileSensoryPersistence(File(dir.path));
      expect(await store.readMode(), isNull);
      expect(await store.readFontScale(), isNull);
    });

    test('treats corrupt preference JSON as missing values', () async {
      final file = await tempFile();
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      await file.writeAsString('not-json');
      final store = FileSensoryPersistence(file);
      expect(await store.readMode(), isNull);
      expect(await store.readFontScale(), isNull);
    });

    test('a slower write cannot override a newer mode', () async {
      final file = await tempFile();
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      final firstWriteEntered = Completer<void>();
      final releaseFirstWrite = Completer<void>();
      var persistCalls = 0;
      final store = FileSensoryPersistence(
        file,
        beforePersist: () async {
          persistCalls++;
          if (persistCalls == 1) {
            firstWriteEntered.complete();
            await releaseFirstWrite.future;
          }
        },
      );
      unawaited(store.writeMode(SensoryMode.sage));
      await firstWriteEntered.future;
      final contrastQueued = store.writeMode(SensoryMode.contrast);
      releaseFirstWrite.complete();
      await contrastQueued;
      await store.writeMode(SensoryMode.clean);
      expect(await store.readMode(), SensoryMode.clean);
    });
  });

  group('JsonEncodedSensoryPersistence', () {
    test('overlapping enqueued saves write once per completed save', () async {
      String? encoded;
      var diskWrites = 0;
      final releaseFirst = Completer<void>();
      final enteredFirst = Completer<void>();
      var persistCalls = 0;
      final store = JsonEncodedSensoryPersistence(
        readRaw: () async => encoded,
        writeRaw: (value) async {
          diskWrites++;
          encoded = value;
        },
        beforePersist: () async {
          persistCalls++;
          if (persistCalls == 1) {
            enteredFirst.complete();
            await releaseFirst.future;
          }
        },
      );
      unawaited(store.writeMode(SensoryMode.sage));
      await enteredFirst.future;
      final contrastQueued = store.writeMode(SensoryMode.contrast);
      releaseFirst.complete();
      await contrastQueued;
      expect(await store.readMode(), SensoryMode.contrast);
      expect(diskWrites, 2);
    });

    test('merges writes with prefs updated in another browser tab', () async {
      String? encoded = '{"sensory_mode":"sage","font_scale":"medium"}';
      final store = JsonEncodedSensoryPersistence(
        readRaw: () async => encoded,
        writeRaw: (value) async => encoded = value,
      );
      await store.writeMode(SensoryMode.sage);
      encoded = '{"sensory_mode":"contrast","font_scale":"large"}';
      await store.writeFontScale(FontScale.small);
      expect(await store.readMode(), SensoryMode.contrast);
      expect(await store.readFontScale(), FontScale.small);
      expect(encoded, contains('"contrast"'));
      expect(encoded, contains('"small"'));
    });

    test('reloads saved preferences from encoded storage', () async {
      String? encoded;
      final store = JsonEncodedSensoryPersistence(
        readRaw: () async => encoded,
        writeRaw: (value) async => encoded = value,
      );
      await store.writeMode(SensoryMode.contrast);
      await store.writeFontScale(FontScale.large);
      final reopened = JsonEncodedSensoryPersistence(
        readRaw: () async => encoded,
        writeRaw: (value) async => encoded = value,
      );
      expect(await reopened.readMode(), SensoryMode.contrast);
      expect(await reopened.readFontScale(), FontScale.large);
    });
  });

  group('WebSensoryPersistence', () {
    test('reports unavailable storage on the VM fallback stub', () async {
      final store = WebSensoryPersistence();
      await expectLater(
        store.writeMode(SensoryMode.sage),
        throwsA(isA<StateError>()),
      );
    });
  });

  group('persistSensoryModeForContainer', () {
    test(
      'does not surface a save error for a redundant follow-up write',
      () async {
        String? encoded;
        var diskWrites = 0;
        final releaseFirst = Completer<void>();
        final enteredFirst = Completer<void>();
        var persistCalls = 0;
        final store = JsonEncodedSensoryPersistence(
          readRaw: () async => encoded,
          writeRaw: (value) async {
            diskWrites++;
            if (diskWrites > 2) {
              throw StateError('redundant write failed');
            }
            encoded = value;
          },
          beforePersist: () async {
            persistCalls++;
            if (persistCalls == 1) {
              enteredFirst.complete();
              await releaseFirst.future;
            }
          },
        );
        final container = ProviderContainer(
          overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);

        unawaited(persistSensoryModeForContainer(container, SensoryMode.sage));
        await enteredFirst.future;
        final contrastSave = persistSensoryModeForContainer(
          container,
          SensoryMode.contrast,
        );
        releaseFirst.complete();
        await contrastSave;

        expect(container.read(sensorySaveFailureProvider), isNull);
        expect(diskWrites, lessThanOrEqualTo(2));
      },
    );

    test('clears font-scale failure when commit includes both keys', () async {
      String? encoded = '{"font_scale":"large"}';
      final store = JsonEncodedSensoryPersistence(
        readRaw: () async => encoded,
        writeRaw: (value) async => encoded = value,
      );
      final container = ProviderContainer(
        overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);
      container
          .read(sensorySaveFailureProvider.notifier)
          .state = const SensorySaveError(
        field: SensoryPersistField.fontScale,
        message: 'blocked',
      );
      await persistSensoryModeForContainer(container, SensoryMode.contrast);
      expect(container.read(sensorySaveFailureProvider), isNull);
      expect(
        store.lastCommittedPreferenceKeys,
        containsAll([
          sensoryPreferenceModeStorageKey,
          sensoryPreferenceFontScaleStorageKey,
        ]),
      );
    });
  });

  group('sensoryBootstrapProvider', () {
    test('keeps defaults when the preference file cannot be read', () async {
      final dir = await Directory.systemTemp.createTemp(
        'sensory_bootstrap_dir_',
      );
      addTearDown(() async {
        if (await dir.exists()) await dir.delete(recursive: true);
      });
      final store = FileSensoryPersistence(File(dir.path));
      final container = ProviderContainer(
        overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      await container.read(sensoryBootstrapProvider.future);
      expect(container.read(fontScaleProvider), FontScale.medium);
      expect(container.read(sensoryModeProvider), SensoryMode.sage);
    });

    test('restores saved font scale from a readable file', () async {
      final file = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}sensory_boot_'
        '${DateTime.now().microsecondsSinceEpoch}.json',
      );
      addTearDown(() async {
        if (await file.exists()) await file.delete();
      });
      await file.writeAsString('{"font_scale":"small"}');
      final container = ProviderContainer(
        overrides: [
          sensoryPersistenceProvider.overrideWithValue(
            FileSensoryPersistence(file),
          ),
        ],
      );
      addTearDown(container.dispose);

      await container.read(sensoryBootstrapProvider.future);
      expect(container.read(fontScaleProvider), FontScale.small);
    });

    test('does not clobber in-flight user mode changes', () async {
      final releaseReads = Completer<void>();
      final store = _StalledSensoryPersistence(releaseReads);
      final container = ProviderContainer(
        overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
      );
      addTearDown(container.dispose);

      final bootstrap = container.read(sensoryBootstrapProvider.future);
      container
          .read(sensoryUserModeMutationGenerationProvider.notifier)
          .update((v) => v + 1);
      container.read(sensoryModeProvider.notifier).state = SensoryMode.contrast;
      releaseReads.complete();
      await bootstrap;
      expect(container.read(sensoryModeProvider), SensoryMode.contrast);
    });

    test(
      'still restores font scale when only mode changes during restore',
      () async {
        final releaseModeRead = Completer<void>();
        final store = _ModeReadStalledPersistence(releaseModeRead);
        final container = ProviderContainer(
          overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
        );
        addTearDown(container.dispose);

        final bootstrap = container.read(sensoryBootstrapProvider.future);
        container
            .read(sensoryUserModeMutationGenerationProvider.notifier)
            .update((v) => v + 1);
        container.read(sensoryModeProvider.notifier).state =
            SensoryMode.contrast;
        releaseModeRead.complete();
        await bootstrap;
        expect(container.read(sensoryModeProvider), SensoryMode.contrast);
        expect(container.read(fontScaleProvider), FontScale.small);
      },
    );
  });
}

final class _ModeReadStalledPersistence implements SensoryPersistence {
  _ModeReadStalledPersistence(this._releaseModeRead);

  final Completer<void> _releaseModeRead;

  @override
  Set<String> get lastCommittedPreferenceKeys => const {};

  @override
  Future<SensoryMode?> readMode() async {
    await _releaseModeRead.future;
    return SensoryMode.charcoal;
  }

  @override
  Future<FontScale?> readFontScale() async => FontScale.small;

  @override
  Future<void> writeFontScale(FontScale scale) async {}

  @override
  Future<void> writeMode(SensoryMode mode) async {}
}

final class _StalledSensoryPersistence implements SensoryPersistence {
  _StalledSensoryPersistence(this._releaseReads);

  final Completer<void> _releaseReads;

  @override
  Set<String> get lastCommittedPreferenceKeys => const {};

  @override
  Future<SensoryMode?> readMode() async {
    await _releaseReads.future;
    return SensoryMode.charcoal;
  }

  @override
  Future<FontScale?> readFontScale() async {
    await _releaseReads.future;
    return FontScale.small;
  }

  @override
  Future<void> writeFontScale(FontScale scale) async {}

  @override
  Future<void> writeMode(SensoryMode mode) async {}
}
