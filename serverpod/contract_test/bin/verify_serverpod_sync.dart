import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart' as pg;
import 'package:refuge_ps_contract_test/contract.dart';
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';

/// Verifies Serverpod `POST /api/auth/token` + `POST /batch` against a live
/// Docker Postgres 16 + PowerSync Open Edition stack (`infra/compose.yaml`).
///
/// Invoked by `tool/verify_powersync.dart`. Requires `PS_JWK_K`,
/// `DATABASE_HOST`, `DATABASE_PORT`, `DATABASE_PASSWORD`, and `PS_HOST_PORT`.
Future<void> main() async {
  final env = Platform.environment;
  final jwtKey = _requireEnv(env, 'PS_JWK_K');
  final dbHost = env['DATABASE_HOST'] ?? '127.0.0.1';
  final dbPort = int.parse(env['DATABASE_PORT'] ?? '5432');
  final pgUser = env['POSTGRES_USER'] ?? 'postgres';
  final pgPassword = env['POSTGRES_PASSWORD'] ?? 'demo-only';
  final psPort = int.parse(_requireEnv(env, 'PS_HOST_PORT'));

  // Intentionally pass DATABASE_NAME=refuge_ps to verify Serverpod ignores it
  // and commits to refuge_powersync as refuge_app.
  final crudTarget = crudDatabaseTarget({
    ...env,
    'DATABASE_HOST': dbHost,
    'DATABASE_PORT': '$dbPort',
    'DATABASE_NAME': 'refuge_ps',
  });
  if (crudTarget.database != 'refuge_powersync') {
    throw StateError('Expected refuge_powersync, got ${crudTarget.database}');
  }
  final crudSql = await connectCrudDatabase(crudTarget);
  final keypair = TestFirebaseKeypair.generate();
  final server = await startServerpodContractHarness(
    crudSql: crudSql,
    jwtKeyB64Url: jwtKey,
    keypair: keypair,
  );
  try {
    final base = Uri.parse('http://127.0.0.1:${server.port}/');
    Future<String> tokenFor(String subject) =>
        mintServerpodToken(base, keypair.signIdToken(subject: subject));

    await expectBackendContract(
      base,
      tokenFor: tokenFor,
      jwtKeyB64Url: jwtKey,
      writeMode: .batch,
      idPrefix: 'docker-sp',
    );
    await expectServerpodContractExtras(
      base,
      tokenFor: tokenFor,
      jwtKeyB64Url: jwtKey,
      demoKeypair: keypair,
      idPrefix: 'docker-sp-x',
    );

    final mayaToken = await tokenFor('maya');
    final alexToken = await tokenFor('alex');

    const reflectionId = 'reflection-serverpod-roundtrip';
    const dmId = 'dm-serverpod-roundtrip';
    final reflectionBatch = {
      'uploadId': 'sp-roundtrip-refl',
      'crud': [
        {
          'op': 'PUT',
          'table': 'sanctuary_reflections',
          'id': reflectionId,
          'opData': {
            'space_id': 'space-notes',
            'author_id': 'maya',
            'author_name': 'Maya',
            'body': 'From Serverpod POST /batch',
          },
        },
      ],
    };
    await _postBatchExpect200(base, mayaToken, reflectionBatch);
    await _postBatchExpect200(base, mayaToken, reflectionBatch);
    await _postBatchExpect200(base, mayaToken, {
      'uploadId': 'sp-roundtrip-dm',
      'crud': [
        {
          'op': 'PUT',
          'table': 'direct_messages',
          'id': dmId,
          'opData': {
            'sender_id': 'maya',
            'recipient_id': 'jordan',
            'sender_name': 'Maya',
            'body': 'Private via Serverpod',
          },
        },
      ],
    });

    final liveCount = await _countReflection(
      host: dbHost,
      port: dbPort,
      database: 'refuge_powersync',
      username: pgUser,
      password: pgPassword,
      id: reflectionId,
    );
    if (liveCount != 1) {
      throw StateError(
        'Expected 1 row in refuge_powersync for $reflectionId, got $liveCount',
      );
    }
    final decoyCount = await _countReflection(
      host: dbHost,
      port: dbPort,
      database: 'refuge_ps',
      username: pgUser,
      password: pgPassword,
      id: reflectionId,
    );
    if (decoyCount != 0) {
      throw StateError(
        'Expected 0 rows in refuge_ps for $reflectionId, got $decoyCount',
      );
    }

    final mayaSynced = await _waitForSync(
      psPort,
      mayaToken,
      requireAll: {
        'sanctuary_reflections:$reflectionId',
        'direct_messages:$dmId',
      },
    );
    if (!mayaSynced.contains('sanctuary_reflections:$reflectionId') ||
        !mayaSynced.contains('direct_messages:$dmId')) {
      throw StateError(
        'PowerSync did not replicate Maya Serverpod rows: $mayaSynced',
      );
    }

    final alexSynced = await _waitForSync(
      psPort,
      alexToken,
      requireAll: {'sanctuary_reflections:$reflectionId'},
    );
    if (!alexSynced.contains('sanctuary_reflections:$reflectionId')) {
      throw StateError('Alex /sync/stream missed Serverpod reflection');
    }
    final leakedDms = alexSynced
        .where((entry) => entry.startsWith('direct_messages:'))
        .toList();
    if (leakedDms.isNotEmpty) {
      throw StateError(
        'Alex /sync/stream leaked private direct messages: $leakedDms',
      );
    }

    stdout.writeln(
      'serverpod-powersync-roundtrip: contract green, refuge_powersync=1 refuge_ps=0, synced to Alex, private message hidden',
    );
  } finally {
    await server.close(force: true);
  }
}

String _requireEnv(Map<String, String> env, String name) {
  final value = env[name];
  if (value == null || value.isEmpty) {
    throw StateError('$name is required');
  }
  return value;
}

Future<void> _postBatchExpect200(
  Uri base,
  String token,
  Map<String, Object?> payload,
) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(base.resolve('batch'));
    request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    request.headers.contentType = ContentType.json;
    request.write(jsonEncode(payload));
    final response = await request.close();
    final body = await utf8.decoder.bind(response).join();
    if (response.statusCode != 200) {
      throw StateError('POST /batch returned ${response.statusCode}: $body');
    }
  } finally {
    client.close(force: true);
  }
}

Future<int> _countReflection({
  required String host,
  required int port,
  required String database,
  required String username,
  required String password,
  required String id,
}) async {
  final conn = await pg.Connection.open(
    pg.Endpoint(
      host: host,
      port: port,
      database: database,
      username: username,
      password: password,
    ),
    settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable),
  );
  try {
    final rows = await conn.execute(
      pg.Sql.named(
        'SELECT count(*)::int FROM public.sanctuary_reflections WHERE id = @id',
      ),
      parameters: {'id': id},
    );
    return rows.single.single! as int;
  } finally {
    await conn.close();
  }
}

Future<Set<String>> _waitForSync(
  int psPort,
  String token, {
  required Set<String> requireAll,
}) async {
  final deadline = DateTime.now().add(const .new(minutes: 2));
  var lastSeen = <String>{};
  while (DateTime.now().isBefore(deadline)) {
    try {
      final seen = await _syncOnce(psPort, token);
      lastSeen = seen;
      if (requireAll.every(seen.contains)) return seen;
    } on _AuthSyncError {
      rethrow;
    } catch (error) {
      stderr.writeln('serverpod sync poll retry: $error');
    }
    await Future<void>.delayed(const .new(seconds: 2));
  }
  return lastSeen;
}

final class _AuthSyncError implements Exception {
  const _AuthSyncError(this.message);
  final String message;

  @override
  String toString() => message;
}

Future<Set<String>> _syncOnce(int psPort, String token) async {
  final client = HttpClient();
  try {
    return await () async {
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:$psPort/sync/stream'),
      );
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/x-ndjson');
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.write(
        jsonEncode({
          'buckets': const <Object?>[],
          'include_checksum': true,
          'parameters': const <String, Object?>{},
          'streams': const {
            'include_defaults': true,
            'subscriptions': <Object?>[],
          },
        }),
      );
      final response = await request.close();
      if (response.statusCode != 200) {
        final body = await response.transform(utf8.decoder).join();
        final message = 'sync/stream returned ${response.statusCode}: $body';
        if (response.statusCode == 401 || response.statusCode == 403) {
          throw _AuthSyncError(message);
        }
        throw StateError(message);
      }
      final synced = <String>{};
      await for (final line
          in response.transform(utf8.decoder).transform(const LineSplitter())) {
        if (line.trim().isEmpty) continue;
        final decoded = jsonDecode(line);
        if (decoded is! Map) continue;
        final batch = decoded['data'];
        if (batch is Map) {
          final rows = batch['data'];
          if (rows is List) {
            for (final entry in rows) {
              if (entry is! Map) continue;
              final type = entry['object_type']?.toString();
              final id = entry['object_id']?.toString();
              if (type == null || id == null) continue;
              final key = '$type:$id';
              if (entry['op'] == 'REMOVE') {
                synced.remove(key);
              } else {
                synced.add(key);
              }
            }
          }
        }
        if (decoded.containsKey('checkpoint_complete')) {
          return synced;
        }
      }
      throw StateError('sync/stream closed before checkpoint_complete');
    }().timeout(const .new(seconds: 15));
  } finally {
    client.close(force: true);
  }
}
