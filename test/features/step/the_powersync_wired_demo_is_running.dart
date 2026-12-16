import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/data/powersync_store.dart';
import 'package:refuge_powersync_demo/src/data/refuge_powersync_connector.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_ui/refuge_ui.dart';

/// Usage: the powersync wired demo is running
Future<void> thePowersyncWiredDemoIsRunning(WidgetTester tester) async {
  final store = FakeSanctuarySyncStore();
  addTearDown(store.close);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
        demoSignedInProvider.overrideWithValue(true),
        sanctuarySyncStoreProvider.overrideWithValue(store),
      ],
      child: const RefugePowerSyncDemoApp(),
    ),
  );
  store.emitHealth(.syncing);
  store.emitReflections([
    const ReflectionNote(
      id: 'r-live-1',
      authorId: 'maya',
      authorName: 'Maya',
      spaceId: 'space-notes',
      body: 'Live synced reflection',
    ),
  ]);
  await tester.pump();
}

/// Minimal stream-backed [SanctuarySyncStore] for fast widget/BDD tests.
class FakeSanctuarySyncStore implements SanctuarySyncStore {
  final _reflections = StreamController<List<ReflectionNote>>.broadcast();
  final _comments = StreamController<List<CommentNote>>.broadcast();
  final _messages = StreamController<List<DirectNote>>.broadcast();
  final _health = StreamController<SyncHealthState>.broadcast();
  final _pending = StreamController<int>.broadcast();
  final _deadLetters = StreamController<List<DeadLetterWrite>>.broadcast();
  final List<DeadLetterWrite> _deadEntries = [];

  @override
  List<DeadLetterWrite> get currentDeadLetters =>
      List.unmodifiable(_deadEntries);

  void emitReflections(List<ReflectionNote> items) => _reflections.add(items);

  void emitHealth(SyncHealthState health) => _health.add(health);

  void emitPending(int count) => _pending.add(count);

  void emitDeadLetter(DeadLetterWrite entry) {
    _deadEntries.add(entry);
    _deadLetters.add(currentDeadLetters);
  }

  @override
  Stream<List<SpaceSummary>> watchSpaces() => Stream.value(const []);

  @override
  Stream<List<ReflectionNote>> watchReflections() => _reflections.stream;

  @override
  Stream<List<CommentNote>> watchComments() => _comments.stream;

  @override
  Stream<List<DirectNote>> watchMessages() => _messages.stream;

  @override
  Stream<SyncHealthState> watchHealth() => _health.stream;

  @override
  Stream<int> watchPendingCount() => _pending.stream;

  @override
  Stream<List<DeadLetterWrite>> watchDeadLetters() => _deadLetters.stream;

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> upsertReflection(
    ReflectionNote note, {
    DateTime? createdAt,
  }) async {}

  @override
  Future<void> upsertComment(
    CommentNote comment, {
    DateTime? createdAt,
  }) async {}

  @override
  Future<void> upsertMessage(
    DirectNote message, {
    required String senderName,
    DateTime? createdAt,
  }) async {}

  @override
  Future<void> close() async {
    await _reflections.close();
    await _comments.close();
    await _messages.close();
    await _health.close();
    await _pending.close();
    await _deadLetters.close();
  }
}
