import 'dart:async';

// material_ui is not shipped in this Flutter SDK yet. The material library
// is the supported import until that package exists.
// ignore: deprecated_member_use
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/data/powersync_store.dart';
import 'package:refuge_powersync_demo/src/data/refuge_powersync_connector.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  group('initializeWithCleanup (#190)', () {
    test(
      'closes underlying SQLite pool and rethrows on init failure',
      () async {
        var closed = 0;
        await expectLater(
          initializeWithCleanup(
            initialize: () async => throw StateError('sqlite open failed'),
            closePool: () async => closed += 1,
          ),
          throwsA(isA<StateError>()),
        );
        expect(closed, 1);
      },
    );

    test('preserves original init error even if pool cleanup throws', () async {
      var closed = 0;
      await expectLater(
        initializeWithCleanup(
          initialize: () async => throw StateError('primary init error'),
          closePool: () async {
            closed += 1;
            throw Exception('secondary close error');
          },
        ),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            'primary init error',
          ),
        ),
      );
      expect(closed, 1);
    });

    test('does not close pool when initialization succeeds', () async {
      var closed = 0;
      await initializeWithCleanup(
        initialize: () async {},
        closePool: () async => closed += 1,
      );
      expect(closed, 0);
    });
  });

  group('RefugeBootstrapApp shutdown coordination (#190)', () {
    testWidgets(
      'waits for queued DemoSessionNotifier writes before closing the store',
      (tester) async {
        final writeGate = Completer<void>();
        final writeStarted = Completer<void>();
        final store = _GatedWriteStore(
          onUpsertReflection: () {
            if (!writeStarted.isCompleted) writeStarted.complete();
            return writeGate.future;
          },
        );

        await tester.pumpWidget(
          ProviderScope(
            overrides: [demoStartsOfflineProvider.overrideWithValue(true)],
            child: RefugeBootstrapApp(openStore: () async => store),
          ),
        );
        await tester.pumpAndSettle();

        final container = ProviderScope.containerOf(
          tester.element(find.byType(RefugePowerSyncDemoApp)),
        );
        container
            .read(demoSessionProvider.notifier)
            .postReflection('Queued reflection before dispose');
        await writeStarted.future;

        // Dispose RefugeBootstrapApp while the SQLite write is still in flight.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();

        expect(store.closed, isFalse);

        // Complete the queued write and verify the store closes immediately after.
        writeGate.complete();
        await tester.pump();
        expect(store.closed, isTrue);
      },
    );
  });
}

class _GatedWriteStore implements SanctuarySyncStore {
  _GatedWriteStore({required this.onUpsertReflection});

  final Future<void> Function() onUpsertReflection;
  var closed = false;

  @override
  List<DeadLetterWrite> get currentDeadLetters => const [];

  @override
  Stream<List<SpaceSummary>> watchSpaces() => Stream.value(const []);

  @override
  Stream<List<ReflectionNote>> watchReflections() => Stream.value(const []);

  @override
  Stream<List<CommentNote>> watchComments() => Stream.value(const []);

  @override
  Stream<List<DirectNote>> watchMessages() => Stream.value(const []);

  @override
  Stream<SyncHealthState> watchHealth() => Stream.value(.offline);

  @override
  Stream<int> watchPendingCount() => Stream.value(0);

  @override
  Stream<List<DeadLetterWrite>> watchDeadLetters() => const Stream.empty();

  @override
  Future<void> connect() async {}

  @override
  Future<void> disconnect() async {}

  @override
  Future<void> upsertReflection(ReflectionNote note, {DateTime? createdAt}) =>
      onUpsertReflection();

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
    closed = true;
  }
}
