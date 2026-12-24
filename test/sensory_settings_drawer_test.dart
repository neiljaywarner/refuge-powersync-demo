// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_preferences.dart';
import 'package:refuge_powersync_demo/src/sensory/sensory_settings_drawer.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/moderation/moderation_controls.dart';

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

  testWidgets('soundscape row explains unavailability in public copy', (
    tester,
  ) async {
    final scaffoldKey = GlobalKey<ScaffoldState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [devChromeEnabledProvider.overrideWithValue(false)],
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
    await tester.scrollUntilVisible(
      find.text('Audio preview is not available yet'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Audio preview is not available yet'), findsOneWidget);
  });

  testWidgets('account settings sheet scrolls on short large-text screens', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(640, 260)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          builder: (context, child) {
            final media = MediaQuery.of(context);
            return MediaQuery(
              data: media.copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            );
          },
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showAccountSettingsSheet(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(SingleChildScrollView),
      ),
      findsOneWidget,
    );
    await tester.ensureVisible(find.byKey(const Key('account_delete')));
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
  Future<void> writeMode(SensoryMode mode) async {
    await _releaseWrite.future;
  }
}
