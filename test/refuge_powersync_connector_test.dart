import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:powersync/powersync.dart' as ps;
import 'package:refuge_powersync_demo/src/data/gateway_write.dart';
import 'package:refuge_powersync_demo/src/data/powersync_schema.dart';
import 'package:refuge_powersync_demo/src/data/powersync_store.dart';
import 'package:refuge_powersync_demo/src/data/refuge_powersync_connector.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';
import 'package:refuge_ui/refuge_ui.dart';

String _fakeJwt({required String sub, int expOffsetSeconds = 3600}) {
  final header = base64Url
      .encode(utf8.encode(jsonEncode({'alg': 'HS256', 'typ': 'JWT'})))
      .replaceAll('=', '');
  final exp =
      DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + expOffsetSeconds;
  final payload = base64Url
      .encode(
        utf8.encode(jsonEncode({'sub': sub, 'aud': 'powersync', 'exp': exp})),
      )
      .replaceAll('=', '');
  return '$header.$payload.sig';
}

void main() {
  group('RefugePowerSyncConnector unit behavior', () {
    test('fetchCredentials returns null when signed out', () async {
      final connector = RefugePowerSyncConnector(
        gatewayBaseUrl: 'http://127.0.0.1:8182',
        powerSyncUrl: 'http://127.0.0.1:8085',
        config: FeatureConfig.communityOnly,
        getFirebaseIdToken: () async => null,
        httpClient: MockClient((_) async => http.Response('unexpected', 500)),
      );
      expect(await connector.fetchCredentials(), isNull);
    });

    test(
      'fetchCredentials exchanges Firebase ID token for PowerSync JWT',
      () async {
        final jwt = _fakeJwt(sub: 'maya');
        late Uri requestedUri;
        late Map<String, Object?> requestedBody;

        final connector = RefugePowerSyncConnector(
          gatewayBaseUrl: 'http://127.0.0.1:8182/',
          powerSyncUrl: 'http://127.0.0.1:8085',
          config: FeatureConfig.communityOnly,
          getFirebaseIdToken: () async => 'firebase-id-token-maya',
          httpClient: MockClient((request) async {
            requestedUri = request.url;
            requestedBody = jsonDecode(request.body) as Map<String, Object?>;
            return http.Response(
              jsonEncode({
                'token': jwt,
                'user': {'id': 'maya'},
              }),
              200,
            );
          }),
        );

        final creds = await connector.fetchCredentials();
        expect(requestedUri.toString(), 'http://127.0.0.1:8182/api/auth/token');
        expect(requestedBody['firebaseIdToken'], 'firebase-id-token-maya');
        expect(creds, isNotNull);
        expect(creds!.endpoint, 'http://127.0.0.1:8085');
        expect(creds.token, jwt);
        expect(creds.userId, 'maya');
        expect(creds.expiresAt, isNotNull);
      },
    );

    test('fetchCredentials throws GatewayAuthException on 401/503', () async {
      final connector = RefugePowerSyncConnector(
        gatewayBaseUrl: 'http://127.0.0.1:8182',
        powerSyncUrl: 'http://127.0.0.1:8085',
        config: FeatureConfig.communityOnly,
        getFirebaseIdToken: () async => 'bad-token',
        httpClient: MockClient((_) async => http.Response('unauthorized', 401)),
      );

      expect(
        connector.fetchCredentials,
        throwsA(
          isA<GatewayAuthException>().having(
            (e) => e.statusCode,
            'status',
            401,
          ),
        ),
      );
    });

    test('LivePowerSyncStore.syncHealthFor maps SyncStatus flags', () {
      expect(
        LivePowerSyncStore.syncHealthFor(
          connected: false,
          connecting: false,
          uploading: false,
          downloading: false,
        ),
        SyncHealthState.offline,
      );
      expect(
        LivePowerSyncStore.syncHealthFor(
          connected: false,
          connecting: true,
          uploading: false,
          downloading: false,
        ),
        SyncHealthState.syncing,
      );
      expect(
        LivePowerSyncStore.syncHealthFor(
          connected: true,
          connecting: false,
          uploading: true,
          downloading: false,
        ),
        SyncHealthState.syncing,
      );
      expect(
        LivePowerSyncStore.syncHealthFor(
          connected: true,
          connecting: false,
          uploading: false,
          downloading: false,
        ),
        SyncHealthState.live,
      );
    });
  });

  group('Real PowerSyncDatabase + ps_crud connector lifecycle', () {
    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('refuge_ps_conn_');
    });

    tearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    Future<ps.PowerSyncDatabase> openTempDb(String name) async {
      final db = ps.PowerSyncDatabase(
        schema: schemaFor(FeatureConfig.communityOnly),
        path: '${tempDir.path}/$name.sqlite',
      );
      await db.initialize();
      return db;
    }

    test(
      'retries transient 503 with identical uploadId, handles 401 refresh, and dead-letters 403 without jamming ps_crud',
      () async {
        final db = await openTempDb('roundtrip');
        final deadLetters = DeadLetterLog();
        final batchUploadIds = <String>[];
        final authTokens = <String>[];
        var jwtCounter = 0;
        var stage = '503';

        final client = MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            jwtCounter += 1;
            final jwt = _fakeJwt(sub: 'maya-$jwtCounter');
            authTokens.add(jwt);
            return http.Response(
              jsonEncode({
                'token': jwt,
                'user': {'id': 'maya'},
              }),
              200,
            );
          }
          if (request.url.path == '/batch') {
            final payload = jsonDecode(request.body) as Map<String, Object?>;
            final uploadId = payload['uploadId'] as String?;
            if (uploadId != null) batchUploadIds.add(uploadId);

            return switch (stage) {
              '503' => http.Response('upstream busy', 503),
              '401' => http.Response('expired', 401),
              '403' => http.Response('forbidden', 403),
              _ => http.Response(
                jsonEncode({'applied': (payload['crud'] as List).length}),
                200,
              ),
            };
          }
          return http.Response('not found', 404);
        });

        final connector = RefugePowerSyncConnector(
          gatewayBaseUrl: 'http://127.0.0.1:8182',
          powerSyncUrl: 'http://127.0.0.1:8085',
          config: FeatureConfig.communityOnly,
          getFirebaseIdToken: () async => 'firebase-maya',
          httpClient: client,
          onDeadLetter: deadLetters.record,
          clock: () => DateTime.utc(2026, 12, 15, 4, 0),
        );
        final store = LivePowerSyncStore(
          database: db,
          connector: connector,
          config: FeatureConfig.communityOnly,
          deadLetters: deadLetters,
        );

        try {
          expect(
            LivePowerSyncStore.syncHealthFromStatus(db.currentStatus),
            SyncHealthState.offline,
          );
          await store.upsertReflection(
            const ReflectionNote(
              id: 'r-transient',
              authorId: 'maya',
              authorName: 'Maya',
              spaceId: 'space-notes',
              body: 'Transient test note',
            ),
          );

          expect((await db.getUploadQueueStats()).count, 1);

          // 1. Transient 503 preserves ps_crud and rethrows.
          await expectLater(
            connector.uploadData(db),
            throwsA(
              isA<GatewayUploadException>().having(
                (e) => e.status,
                'status',
                503,
              ),
            ),
          );
          expect((await db.getUploadQueueStats()).count, 1);

          // 2. Auth 401 invalidates cached JWT and keeps exact uploadId.
          stage = '401';
          await expectLater(
            connector.uploadData(db),
            throwsA(
              isA<GatewayUploadException>().having(
                (e) => e.status,
                'status',
                401,
              ),
            ),
          );
          expect((await db.getUploadQueueStats()).count, 1);

          // 3. Recovery 200 refreshes JWT and drains ps_crud with the SAME uploadId.
          stage = '200';
          await connector.uploadData(db);
          expect(authTokens, hasLength(2));
          expect(batchUploadIds, hasLength(3));
          expect(batchUploadIds.toSet(), hasLength(1));
          expect((await db.getUploadQueueStats()).count, 0);

          // 4. Permanent 403 dead-letters without throwing and unblocks future writes.
          stage = '403';
          await store.upsertReflection(
            const ReflectionNote(
              id: 'r-forbidden',
              authorId: 'other',
              authorName: 'Other',
              spaceId: 'space-notes',
              body: 'Cross-owner rejected note',
            ),
          );
          await connector.uploadData(db);
          expect((await db.getUploadQueueStats()).count, 0);
          expect(deadLetters.entries, hasLength(1));
          expect(
            deadLetters.entries.single.line,
            'Rejected (403) PUT sanctuary_reflections (r-forbidden)',
          );

          // 5. Subsequent valid write succeeds because ps_crud was cleared.
          stage = '200';
          await store.upsertReflection(
            const ReflectionNote(
              id: 'r-after-dead-letter',
              authorId: 'maya',
              authorName: 'Maya',
              spaceId: 'space-notes',
              body: 'Unblocked follow-up note',
            ),
          );
          await connector.uploadData(db);
          expect((await db.getUploadQueueStats()).count, 0);
        } finally {
          await store.close();
        }
      },
    );

    test(
      'multi-chunk transaction dead-letters failing 403 chunk while preserving confirmed prefix and completing remaining ops',
      () async {
        final db = await openTempDb('multi_chunk');
        final deadLetters = DeadLetterLog();
        final postedTitles = <List<String>>[];
        final postedUploadIds = <String?>[];

        final client = MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(
              jsonEncode({'token': _fakeJwt(sub: 'maya')}),
              200,
            );
          }
          final body = jsonDecode(request.body) as Map<String, Object?>;
          final crud = (body['crud'] as List).cast<Map<String, Object?>>();
          final ids = [for (final op in crud) op['id'] as String];
          postedTitles.add(ids);
          postedUploadIds.add(body['uploadId'] as String?);
          // Reject chunk 2 containing r-50 with HTTP 403; accept chunk 1 & 3.
          if (ids.contains('r-50')) {
            return http.Response('forbidden middle chunk', 403);
          }
          return http.Response(jsonEncode({'applied': ids.length}), 200);
        });

        final connector = RefugePowerSyncConnector(
          gatewayBaseUrl: 'http://127.0.0.1:8182',
          powerSyncUrl: 'http://127.0.0.1:8085',
          config: FeatureConfig.communityOnly,
          getFirebaseIdToken: () async => 'firebase-maya',
          httpClient: client,
          onDeadLetter: deadLetters.record,
        );

        try {
          await db.writeTransaction((tx) async {
            for (var i = 0; i < 105; i++) {
              await tx.execute(
                'INSERT OR REPLACE INTO sanctuary_reflections '
                '(id, space_id, author_id, author_name, body, created_at) '
                'VALUES (?, ?, ?, ?, ?, ?)',
                [
                  'r-$i',
                  'space-notes',
                  'maya',
                  'Maya',
                  'Bulk note $i',
                  '2026-12-15T04:00:00Z',
                ],
              );
            }
          });

          await connector.uploadData(db);
          expect((await db.getUploadQueueStats()).count, 0);
          // Chunk 0 (50), Chunk 1 (50 -> 403), Chunk 0 idempotent replay (50), Chunk 2 (5 -> 200).
          expect(postedTitles, hasLength(4));
          expect(postedTitles[0], hasLength(50));
          expect(postedTitles[2], hasLength(50));
          expect(postedUploadIds[0], isNotNull);
          expect(postedUploadIds[2], postedUploadIds[0]);
          expect(postedTitles[3], hasLength(5));
          expect(deadLetters.entries, hasLength(50));
        } finally {
          await deadLetters.dispose();
          connector.close();
          await db.close();
        }
      },
    );

    test(
      'double-tap coalesce and reactive PowerSync watch sync into DemoSession',
      () async {
        final db = await openTempDb('session_wire');
        final deadLetters = DeadLetterLog();
        final connector = RefugePowerSyncConnector(
          gatewayBaseUrl: 'http://127.0.0.1:8182',
          powerSyncUrl: 'http://127.0.0.1:8085',
          config: FeatureConfig.communityOnly,
          getFirebaseIdToken: () async => null,
          httpClient: MockClient((_) async => http.Response('ok', 200)),
          onDeadLetter: deadLetters.record,
        );
        final store = LivePowerSyncStore(
          database: db,
          connector: connector,
          config: FeatureConfig.communityOnly,
          deadLetters: deadLetters,
        );
        final container = ProviderContainer(
          overrides: [
            featureConfigProvider.overrideWithValue(
              FeatureConfig.communityOnly,
            ),
            demoClockProvider.overrideWithValue(
              DateTime.utc(2026, 12, 15, 4, 0),
            ),
            sanctuarySyncStoreProvider.overrideWithValue(store),
          ],
        );

        Future<void> waitUntil(bool Function() predicate) async {
          final deadline = DateTime.now().add(const Duration(seconds: 2));
          while (DateTime.now().isBefore(deadline) && !predicate()) {
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        }

        try {
          container.read(demoSessionProvider);
          container.read(demoSessionProvider.notifier).repeatReflection();
          await container.read(demoSessionProvider.notifier).flush();
          await waitUntil(
            () => container.read(demoSessionProvider).reflections.length == 1,
          );

          // Double tap with identical deterministic ID coalesces to 1 SQLite row.
          final countRow = await db.get(
            'SELECT count(*) AS count FROM sanctuary_reflections',
          );
          expect(countRow['count'], 1);
          expect(
            container.read(demoSessionProvider).reflections.map((r) => r.body),
            ['A quiet note'],
          );

          // Simulate a second client row arriving through SQLite.
          await db.execute(
            'INSERT OR REPLACE INTO sanctuary_reflections '
            '(id, space_id, author_id, author_name, body, created_at) '
            'VALUES (?, ?, ?, ?, ?, ?)',
            [
              'r-from-client-2',
              'space-notes',
              'alex',
              'Alex',
              'Synced from client 2',
              '2026-12-15T04:01:00Z',
            ],
          );

          await waitUntil(
            () => container.read(demoSessionProvider).reflections.length >= 2,
          );
          expect(
            container.read(demoSessionProvider).reflections.map((r) => r.body),
            ['A quiet note', 'Synced from client 2'],
          );
        } finally {
          container.dispose();
          await store.close();
        }
      },
    );

    test(
      'watchHealth seeds initial offline status, watchSpaces streams ordered rows, and >64 KiB write dead-letters without jamming ps_crud',
      () async {
        final db = await openTempDb('oversized_and_spaces');
        final deadLetters = DeadLetterLog();
        final postedIds = <String>[];

        final client = MockClient((request) async {
          if (request.url.path == '/api/auth/token') {
            return http.Response(
              jsonEncode({'token': _fakeJwt(sub: 'maya')}),
              200,
            );
          }
          final body = jsonDecode(request.body) as Map<String, Object?>;
          final crud = (body['crud'] as List).cast<Map<String, Object?>>();
          postedIds.addAll([for (final op in crud) op['id'] as String]);
          return http.Response(jsonEncode({'applied': crud.length}), 200);
        });

        final connector = RefugePowerSyncConnector(
          gatewayBaseUrl: 'http://127.0.0.1:8182',
          powerSyncUrl: 'http://127.0.0.1:8085',
          config: FeatureConfig.communityOnly,
          getFirebaseIdToken: () async => 'firebase-maya',
          httpClient: client,
          onDeadLetter: deadLetters.record,
        );
        final store = LivePowerSyncStore(
          database: db,
          connector: connector,
          config: FeatureConfig.communityOnly,
          deadLetters: deadLetters,
        );

        try {
          expect(await store.watchHealth().first, SyncHealthState.offline);

          await db.execute(
            'INSERT OR REPLACE INTO sanctuary_spaces '
            '(id, slug, title, description, sort_order, created_at) '
            'VALUES (?, ?, ?, ?, ?, ?), (?, ?, ?, ?, ?, ?)',
            [
              'space-2',
              'prayers',
              'Prayers',
              'Second room',
              2,
              '2026-12-15T04:00:00Z',
              'space-1',
              'notes',
              'Notes',
              'First room',
              1,
              '2026-12-15T04:00:00Z',
            ],
          );
          final spaces = await store.watchSpaces().first;
          expect(spaces.map((s) => s.slug), ['notes', 'prayers']);

          // Enqueue an oversized single write (> 64 KiB) followed by a normal write.
          await store.upsertReflection(
            ReflectionNote(
              id: 'r-oversized',
              authorId: 'maya',
              authorName: 'Maya',
              spaceId: 'space-notes',
              body: 'A' * 70000,
            ),
          );
          await store.upsertReflection(
            const ReflectionNote(
              id: 'r-small-ok',
              authorId: 'maya',
              authorName: 'Maya',
              spaceId: 'space-notes',
              body: 'Small follow-up note',
            ),
          );

          await connector.uploadData(db);
          expect((await db.getUploadQueueStats()).count, 0);
          expect(postedIds, ['space-2', 'space-1', 'r-small-ok']);
          expect(deadLetters.entries, hasLength(1));
          expect(deadLetters.entries.single.status, 413);
          expect(deadLetters.entries.single.id, 'r-oversized');
        } finally {
          await store.close();
        }
      },
    );
  });
}
