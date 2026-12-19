// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_preferences.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_settings_drawer.dart';
import 'dart:async';

import 'package:refuge_ui/refuge_ui.dart';

void main() {
  testWidgets('shows retry when mode save fails then saves latest pick', (
    tester,
  ) async {
    final store = _FlakySensoryPersistence();
    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
        child: MaterialApp(
          home: Scaffold(
            key: scaffoldKey,
            drawer: const Drawer(child: SensorySettingsDrawer()),
            body: const SizedBox.shrink(),
          ),
        ),
      ),
    );
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.text('High Contrast'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sensory_save_error_banner')), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);

    await tester.tap(find.text('Monastic Dark'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sensory_save_error_banner')), findsOneWidget);

    store.allowWrites = true;
    await tester.tap(find.byKey(const Key('sensory_save_retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sensory_save_error_banner')), findsNothing);
    expect(store.lastMode, SensoryMode.charcoal);
  });

  testWidgets('does not use disposed ref when drawer closes during save', (
    tester,
  ) async {
    final store = _SlowSensoryPersistence();
    final scaffoldKey = GlobalKey<ScaffoldState>();
    var showDrawer = true;
    late StateSetter setDrawerVisible;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [sensoryPersistenceProvider.overrideWithValue(store)],
        child: MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              setDrawerVisible = setState;
              return Scaffold(
                key: scaffoldKey,
                drawer: showDrawer
                    ? const Drawer(child: SensorySettingsDrawer())
                    : null,
                body: const SizedBox.shrink(),
              );
            },
          ),
        ),
      ),
    );
    scaffoldKey.currentState!.openDrawer();
    await tester.pumpAndSettle();
    await tester.tap(find.text('High Contrast'));
    await tester.pump();
    setDrawerVisible(() => showDrawer = false);
    await tester.pump();
    expect(find.byType(SensorySettingsDrawer), findsNothing);
    store.releaseWrite();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

final class _FlakySensoryPersistence implements SensoryPersistence {
  bool allowWrites = false;
  SensoryMode? lastMode;

  @override
  Set<String> get lastCommittedPreferenceKeys => {
    if (lastMode != null) sensoryPreferenceModeStorageKey,
  };

  @override
  Future<FontScale?> readFontScale() async => FontScale.medium;

  @override
  Future<SensoryMode?> readMode() async => lastMode ?? SensoryMode.sage;

  @override
  Future<void> writeFontScale(FontScale scale) async {
    if (!allowWrites) throw StateError('blocked');
  }

  @override
  Future<bool?> readFollowSystemTextScaler() async => null;

  @override
  Future<void> writeFollowSystemTextScaler(bool follow) async {
    if (!allowWrites) throw StateError('blocked');
  }

  @override
  Future<void> writeMode(SensoryMode mode) async {
    if (!allowWrites) throw StateError('blocked');
    lastMode = mode;
  }
}

final class _SlowSensoryPersistence implements SensoryPersistence {
  final _releaseWrite = Completer<void>();

  void releaseWrite() {
    if (!_releaseWrite.isCompleted) _releaseWrite.complete();
  }

  @override
  Set<String> get lastCommittedPreferenceKeys => {
    sensoryPreferenceModeStorageKey,
  };

  @override
  Future<FontScale?> readFontScale() async => FontScale.medium;

  @override
  Future<SensoryMode?> readMode() async => SensoryMode.sage;

  @override
  Future<void> writeFontScale(FontScale scale) async {}

  @override
  Future<bool?> readFollowSystemTextScaler() async => null;

  @override
  Future<void> writeFollowSystemTextScaler(bool follow) async {}

  @override
  Future<void> writeMode(SensoryMode mode) async {
    await _releaseWrite.future;
  }
}
