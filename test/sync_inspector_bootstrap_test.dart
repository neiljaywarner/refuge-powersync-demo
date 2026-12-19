import 'dart:async';
import 'dart:io';

// material_ui is not shipped in this Flutter SDK yet.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:refuge_powersync_demo/main.dart';
import 'package:refuge_powersync_demo/src/data/powersync_store.dart';
import 'package:refuge_powersync_demo/src/data/refuge_powersync_connector.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/tenant/tenant_pack.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_ui/refuge_ui.dart';

void main() {
  group('DeadLetterWrite inspector labels', () {
    test(
      'HTTP rejections keep the status code and expose a truncated message',
      () {
        final write = DeadLetterWrite(
          op: 'PUT',
          table: 'sanctuary_reflections',
          id: 'r-bad',
          status: 403,
          message: 'Forbidden cross-owner write',
          recordedAt: DateTime.utc(2026, 12, 19),
        );
        expect(write.isLocalError, isFalse);
        expect(write.line, 'Rejected (403) PUT sanctuary_reflections (r-bad)');
        expect(write.inspectorMessage, 'Forbidden cross-owner write');
      },
    );

    test(
      'local SQLite stream errors are labeled Local error and include the message',
      () {
        final write = DeadLetterWrite(
          op: 'STORE',
          table: 'sqlite',
          id: 'stream',
          status: 0,
          message: 'Bad state: initialize() must be called before watch()',
          recordedAt: DateTime.utc(2026, 12, 19),
        );
        expect(write.isLocalError, isTrue);
        expect(write.line, isNot(contains('Rejected (500)')));
        expect(write.line, isNot(contains('(500)')));
        expect(
          write.line,
          'Local error STORE sqlite (stream): '
          'Bad state: initialize() must be called before watch()',
        );
      },
    );

    test('inspector messages redact tokens and truncate long text', () {
      const jwt =
          'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJzdWIiOiJtYXlhIn0.signature';
      final write = DeadLetterWrite(
        op: 'CONNECT',
        table: 'powersync',
        id: 'connection',
        status: 0,
        message:
            'Authorization: Bearer $jwt firebaseIdToken=$jwt ${'detail ' * 40}',
        recordedAt: DateTime.utc(2026, 12, 19),
      );
      expect(write.inspectorMessage, isNot(contains(jwt)));
      expect(write.inspectorMessage, contains('[redacted'));
      expect(
        write.inspectorMessage.length,
        lessThanOrEqualTo(deadLetterInspectorMessageLimit + 1),
      );
      expect(
        write.line,
        startsWith('Local error CONNECT powersync (connection)'),
      );
      expect(write.line, isNot(contains(jwt)));
    });

    test(
      'sanitizer redacts quoted JSON credential fields before truncation',
      () {
        const secret = 'opaque-refresh-secret-value';
        final sanitized = sanitizeDeadLetterMessage(
          '{"refresh_token":"$secret","firebaseIdToken":"$secret"}',
        );
        expect(sanitized, isNot(contains(secret)));
        expect(sanitized, contains('refresh_token=[redacted]'));
        expect(sanitized, contains('firebaseIdToken=[redacted]'));
        expect(sanitized, isNot(contains(r'$1=')));
      },
    );
  });

  group('DemoSessionNotifier store bootstrap', () {
    test('connects the live store when the session starts online', () async {
      final store = _RecordingSyncStore();
      addTearDown(store.close);
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          sanctuarySyncStoreProvider.overrideWithValue(store),
        ],
      );
      addTearDown(container.dispose);

      container.read(demoSessionProvider);
      await Future<void>.delayed(Duration.zero);
      expect(store.connectCalls, 1);
      expect(store.disconnectCalls, 0);
    });

    test('skips connect when the session starts explicitly offline', () async {
      final store = _RecordingSyncStore();
      addTearDown(store.close);
      final container = ProviderContainer(
        overrides: [
          featureConfigProvider.overrideWithValue(FeatureConfig.communityOnly),
          sanctuarySyncStoreProvider.overrideWithValue(store),
          demoStartsOfflineProvider.overrideWithValue(true),
        ],
      );
      addTearDown(container.dispose);

      final session = container.read(demoSessionProvider);
      await Future<void>.delayed(Duration.zero);
      expect(session.offline, isTrue);
      expect(store.connectCalls, 0);
    });

    test(
      'seeded sessions honor startup offline when no live store is attached',
      () {
        const pack = BundledTenantPack(
          slug: 'belong',
          displayName: 'Belong',
          primaryColorHex: '#0F766E',
          featureConfig: FeatureConfig.communityOnly,
          copy: {},
          showWeeklyStudyCard: false,
          seedReflections: [
            TenantSeedReflection(
              id: 'seed-1',
              authorName: 'Seed',
              body: 'Seeded note',
            ),
          ],
        );
        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            applyTenantSeedProvider.overrideWithValue(true),
            demoStartsOfflineProvider.overrideWithValue(true),
            bundledTenantPackProvider.overrideWith(
              () => _PinnedBundledTenantPack(pack),
            ),
          ],
        );
        addTearDown(container.dispose);

        final session = container.read(demoSessionProvider);
        expect(session.offline, isTrue);
        expect(session.liveSyncState, isNull);
        expect(session.reflections.single.body, 'Seeded note');
      },
    );

    test(
      'startup offline without a store keeps pending count on local crud',
      () {
        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            demoStartsOfflineProvider.overrideWithValue(true),
          ],
        );
        addTearDown(container.dispose);

        final notifier = container.read(demoSessionProvider.notifier);
        notifier.postReflection('Queued while offline');
        final session = container.read(demoSessionProvider);
        expect(session.offline, isTrue);
        expect(session.liveSyncState, isNull);
        expect(session.effectivePendingCount, session.crud.length);
        expect(session.effectivePendingCount, greaterThan(0));
      },
    );

    test(
      'records a local CONNECT error without crashing when connect throws',
      () async {
        final store = _RecordingSyncStore(connectError: StateError('no radio'));
        addTearDown(store.close);
        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            sanctuarySyncStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        container.read(demoSessionProvider);
        await Future<void>.delayed(Duration.zero);
        final session = container.read(demoSessionProvider);
        expect(session.deadLetters, hasLength(1));
        expect(session.deadLetters.single.status, 0);
        expect(
          session.deadLetters.single.line,
          contains('Local error CONNECT powersync (connection)'),
        );
        expect(session.deadLetters.single.line, contains('no radio'));
        expect(session.deadLetters.single.line, isNot(contains('(500)')));
      },
    );

    test(
      'SQLite watch stream errors are local inspector lines, not HTTP 500s',
      () async {
        final store = _RecordingSyncStore(
          reflections: Stream.error(StateError('sqlite worker closed')),
        );
        addTearDown(store.close);
        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            sanctuarySyncStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        container.read(demoSessionProvider);
        await Future<void>.delayed(Duration.zero);
        final session = container.read(demoSessionProvider);
        expect(session.deadLetters, isNotEmpty);
        expect(session.deadLetters.every((entry) => entry.status == 0), isTrue);
        expect(
          session.deadLetters.map((entry) => entry.line),
          contains(
            'Local error STORE sqlite (stream): Bad state: sqlite worker closed',
          ),
        );
        expect(
          session.deadLetters.map((entry) => entry.line).join('\n'),
          isNot(contains('Rejected (500) STORE sqlite (stream)')),
        );
      },
    );
  });

  group('LivePowerSyncStore.open bootstrap', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('refuge_ps_boot_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test(
      'awaits initialize before watch streams and does not emit STORE sqlite errors',
      () async {
        final store = await LivePowerSyncStore.open(
          path: '${tempDir.path}/boot.sqlite',
          endpoints: const RefugeEndpointConfig(
            gatewayBaseUrl: 'http://127.0.0.1:8182',
            powerSyncUrl: 'http://127.0.0.1:8085',
          ),
          config: FeatureConfig.communityOnly,
          getFirebaseIdToken: () async => null,
        );
        addTearDown(store.close);

        expect(await store.watchReflections().first, isEmpty);
        expect(await store.watchComments().first, isEmpty);
        expect(await store.watchMessages().first, isEmpty);
        expect(await store.watchPendingCount().first, 0);

        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            sanctuarySyncStoreProvider.overrideWithValue(store),
          ],
        );
        addTearDown(container.dispose);

        container.read(demoSessionProvider);
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final session = container.read(demoSessionProvider);
        expect(
          session.deadLetters.where(
            (entry) => entry.op == 'STORE' && entry.table == 'sqlite',
          ),
          isEmpty,
        );
        expect(
          session.deadLetters.map((entry) => entry.line).join('\n'),
          isNot(contains('STORE sqlite (stream)')),
        );
      },
    );
  });

  group('RefugeBootstrapApp store initialize', () {
    setUp(rootBundle.clear);

    testWidgets(
      'shows retry when PowerSync initialize fails instead of skipping runApp',
      (tester) async {
        await tester.pumpWidget(
          ProviderScope(
            child: RefugeBootstrapApp(
              openStore: () async => throw StateError('sqlite init failed'),
            ),
          ),
        );
        await tester.pump();
        await tester.pumpAndSettle();
        expect(find.textContaining('Failed to start:'), findsOneWidget);
        expect(find.textContaining('sqlite init failed'), findsOneWidget);
        expect(find.text('Retry'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);
      },
    );

    testWidgets(
      'successful bootstrap binds the store and persists edits to SQLite',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync('refuge_ps_ui_');
        addTearDown(() {
          if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
        });
        late final LivePowerSyncStore store;
        // PowerSync initialize uses real I/O that FakeAsync never completes.
        await tester.runAsync(() async {
          store = await LivePowerSyncStore.open(
            path: '${tempDir.path}/boot.sqlite',
            endpoints: const RefugeEndpointConfig(
              gatewayBaseUrl: 'http://127.0.0.1:8182',
              powerSyncUrl: 'http://127.0.0.1:8085',
            ),
            config: FeatureConfig.communityOnly,
            getFirebaseIdToken: () async => null,
          );
        });
        await tester.pumpWidget(
          ProviderScope(
            overrides: [demoStartsOfflineProvider.overrideWithValue(true)],
            child: RefugeBootstrapApp(openStore: () async => store),
          ),
        );
        await tester.pump();
        expect(find.byType(RefugePowerSyncDemoApp), findsOneWidget);

        final container = ProviderScope.containerOf(
          tester.element(find.byType(RefugePowerSyncDemoApp)),
        );
        expect(container.read(sanctuarySyncStoreProvider), same(store));

        // Persist uses real SQLite I/O, so the write must start on the real
        // async clock; FakeAsync never completes that Future.
        await tester.runAsync(() async {
          container
              .read(demoSessionProvider.notifier)
              .postReflection('Bootstrap persisted note');
          await container.read(demoSessionProvider.notifier).flush();
        });
        await tester.pump();

        final row = await tester.runAsync(
          () => store.database.get(
            'SELECT count(*) AS count FROM sanctuary_reflections',
          ),
        );
        expect(row!['count'], 1);
        expect(
          container.read(demoSessionProvider).reflections.single.body,
          'Bootstrap persisted note',
        );
      },
    );
  });
}

/// Stream-backed store that records connect/disconnect for bootstrap tests.
class _RecordingSyncStore implements SanctuarySyncStore {
  _RecordingSyncStore({
    this.connectError,
    Stream<List<ReflectionNote>>? reflections,
  }) : _reflections = reflections ?? Stream<List<ReflectionNote>>.multi((_) {});

  final Object? connectError;
  final Stream<List<ReflectionNote>> _reflections;
  var connectCalls = 0;
  var disconnectCalls = 0;

  @override
  List<DeadLetterWrite> get currentDeadLetters => const [];

  @override
  Stream<List<SpaceSummary>> watchSpaces() => Stream.value(const []);

  @override
  Stream<List<ReflectionNote>> watchReflections() => _reflections;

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
  Future<void> connect() async {
    connectCalls += 1;
    final error = connectError;
    if (error != null) throw error;
  }

  @override
  Future<void> disconnect() async {
    disconnectCalls += 1;
  }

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
  Future<void> close() async {}
}

class _PinnedBundledTenantPack extends ActiveBundledTenantPack {
  _PinnedBundledTenantPack(this.pack);

  final BundledTenantPack pack;

  @override
  BundledTenantPack build() => pack;
}
