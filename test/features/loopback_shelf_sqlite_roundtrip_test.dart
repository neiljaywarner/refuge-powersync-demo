import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:powersync/powersync.dart' as ps;
import 'package:refuge_powersync_demo/src/data/powersync_schema.dart';
import 'package:refuge_powersync_demo/src/data/powersync_store.dart';
import 'package:refuge_powersync_demo/src/data/refuge_powersync_connector.dart';
import 'package:refuge_powersync_demo/src/features/feature_config.dart';
import 'package:refuge_powersync_demo/src/ui/demo_session.dart';

String _mintJwt({required String sub}) {
  String encode(Map<String, Object?> map) =>
      base64Url.encode(utf8.encode(jsonEncode(map))).replaceAll('=', '');
  final exp = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000 + 3600;
  return '${encode({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${encode({'sub': sub, 'aud': 'powersync', 'exp': exp})}.sig';
}

final class _CapturedBatch {
  const _CapturedBatch({required this.authorization, required this.body});

  final String? authorization;
  final Map<String, Object?> body;
}

final class _LoopbackGateway {
  _LoopbackGateway._(this.server, this.jwt);

  final HttpServer server;
  final String jwt;
  int tokenRequests = 0;
  final List<_CapturedBatch> batches = [];
  bool rejectReadOnly = false;

  String get baseUrl => 'http://127.0.0.1:${server.port}';

  static Future<_LoopbackGateway> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final gateway = _LoopbackGateway._(server, _mintJwt(sub: 'maya'));
    server.listen(gateway._handle);
    return gateway;
  }

  Future<void> _handle(HttpRequest req) async {
    final rawBody = await utf8.decoder.bind(req).join();
    final path = req.uri.path;
    if (req.method == 'POST' && path == '/api/auth/token') {
      tokenRequests += 1;
      req.response
        ..statusCode = HttpStatus.ok
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'token': jwt,
            'user': {'id': 'maya'},
          }),
        );
      await req.response.close();
      return;
    }
    if (req.method == 'POST' && path == '/batch') {
      final decoded = jsonDecode(rawBody) as Map<String, Object?>;
      batches.add(_CapturedBatch(authorization: req.headers.value('authorization'), body: decoded));
      if (rejectReadOnly) {
        req.response
          ..statusCode = HttpStatus.forbidden
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'error': 'demo_read_only'}));
      } else {
        req.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json
          ..write(jsonEncode({'ok': true}));
      }
      await req.response.close();
      return;
    }
    req.response
      ..statusCode = HttpStatus.notFound
      ..write('not found');
    await req.response.close();
  }

  Future<void> close() => server.close(force: true);
}

void main() {
  late Directory tempDir;
  late _LoopbackGateway gateway;
  late ps.PowerSyncDatabase database;
  late http.Client httpClient;
  late DeadLetterLog deadLetters;
  late RefugePowerSyncConnector connector;
  late LivePowerSyncStore store;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('ps-loopback-darkbox-');
    gateway = await _LoopbackGateway.start();
    database = ps.PowerSyncDatabase(
      schema: schemaFor(FeatureConfig.communityOnly),
      path: '${tempDir.path}/loopback.db',
    );
    await database.initialize();
    httpClient = http.Client();
    deadLetters = DeadLetterLog();
    connector = RefugePowerSyncConnector(
      gatewayBaseUrl: gateway.baseUrl,
      powerSyncUrl: gateway.baseUrl,
      config: FeatureConfig.communityOnly,
      getFirebaseIdToken: () async => 'firebase-id-token-maya',
      httpClient: httpClient,
      onDeadLetter: deadLetters.record,
    );
    store = LivePowerSyncStore(
      database: database,
      connector: connector,
      config: FeatureConfig.communityOnly,
      deadLetters: deadLetters,
    );
  });

  tearDown(() async {
    httpClient.close();
    await store.close();
    await deadLetters.dispose();
    await gateway.close();
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  group('Loopback HTTP + real SQLite PowerSyncDatabase dark-box round-trip', () {
    test('authenticated reflection persists in SQLite and uploads to /batch', () async {
      const note = ReflectionNote(
        id: 'r-loop-1',
        spaceId: 'space-notes',
        authorId: 'maya',
        authorName: 'Maya',
        body: 'Loopback SQLite reflection',
      );
      await store.upsertReflection(note, createdAt: DateTime.utc(2026, 12, 29, 1));

      final watched = await store.watchReflections().first;
      expect(watched.map((r) => r.body), contains('Loopback SQLite reflection'));

      await connector.uploadData(database);

      expect(gateway.tokenRequests, 1);
      expect(gateway.batches, hasLength(1));
      final batch = gateway.batches.single;
      expect(batch.authorization, 'Bearer ${gateway.jwt}');
      final crud = batch.body['crud']! as List<Object?>;
      final item = crud.single! as Map<String, Object?>;
      expect(item['table'], 'sanctuary_reflections');
      final opData = item['opData']! as Map<String, Object?>;
      expect(opData['body'], 'Loopback SQLite reflection');
      expect(await database.getNextCrudTransaction(), isNull);
    });

    test('read-only demo HTTP 403 drains ps_crud and records dead letter', () async {
      gateway.rejectReadOnly = true;

      const note = ReflectionNote(
        id: 'r-loop-blocked',
        spaceId: 'space-notes',
        authorId: 'maya',
        authorName: 'Maya',
        body: 'Blocked demo reflection',
      );
      await store.upsertReflection(note, createdAt: DateTime.utc(2026, 12, 29, 1));

      await connector.uploadData(database);

      expect(gateway.batches, hasLength(1));
      expect(await database.getNextCrudTransaction(), isNull);
      expect(store.currentDeadLetters, hasLength(1));
      final entry = store.currentDeadLetters.single;
      expect(entry.status, 403);
      expect(entry.table, 'sanctuary_reflections');
    });
  });
}
