import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:refuge_ps_contract_test/contract.dart';
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/web/routes/health_route.dart';
import 'package:serverpod/serverpod.dart' show Method;
import 'package:serverpod_embedded_postgres/serverpod_embedded_postgres.dart';
import 'package:test/test.dart';

const _jwkKey = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyEhISE';
const _testPassword = 'test-only';
final _fixedNow = DateTime.utc(2026, 12, 14, 12);

void main() {
  Directory? pgDataDir;
  EmbeddedPostgresHarness? pgCluster;
  late int pgPort;

  setUpAll(() async {
    final dir = await Directory.systemTemp.createTemp('contract-pg-');
    pgDataDir = dir;
    try {
      final cluster = await EmbeddedPostgresHarness.start(dir);
      pgCluster = cluster;
      pgPort = cluster.port;
    } catch (_) {
      pgDataDir = null;
      if (dir.existsSync()) {
        await dir.delete(recursive: true);
      }
      rethrow;
    }
  });

  tearDownAll(() async {
    await closeCrudDatabases();
    await pgCluster?.stop();
    final dir = pgDataDir;
    if (dir != null && dir.existsSync()) {
      await dir.delete(recursive: true);
    }
  });

  test(
    'Serverpod passes the shared contract and writes refuge_powersync only',
    () async {
      final healthRoute = HealthRoute();
      expect(healthRoute.methods, {Method.get});

      final keypair = TestFirebaseKeypair.generate();
      // Pass DATABASE_NAME=refuge_ps intentionally to prove Serverpod writes
      // refuge_powersync (not the scaffold database).
      final target = crudDatabaseTarget({
        'DATABASE_HOST': '127.0.0.1',
        'DATABASE_PORT': '$pgPort',
        'DATABASE_NAME': 'refuge_ps',
        'DATABASE_PASSWORD': _testPassword,
      });
      expect(target.database, 'refuge_powersync');
      final crudSql = await connectCrudDatabase(target);

      final harness = await startServerpodContractHarness(
        crudSql: crudSql,
        jwtKeyB64Url: _jwkKey,
        keypair: keypair,
        clock: () => _fixedNow,
      );
      addTearDown(harness.close);

      final base = harness.base;
      Future<String> tokenFor(String subject) => mintServerpodToken(
        base,
        keypair.signIdToken(subject: subject, now: _fixedNow),
      );

      await expectBackendContract(
        base,
        tokenFor: tokenFor,
        jwtKeyB64Url: _jwkKey,
        writeMode: .batch,
        idPrefix: 'contract-sp',
        clock: () => _fixedNow,
      );
      await expectServerpodContractExtras(
        base,
        tokenFor: tokenFor,
        jwtKeyB64Url: _jwkKey,
        demoKeypair: keypair,
        idPrefix: 'contract-sp-x',
        clock: () => _fixedNow,
      );

      final client = HttpClient();
      try {
        final mayaToken = await tokenFor('maya');
        final req = await client.postUrl(base.resolve('batch'));
        req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $mayaToken');
        req.headers.contentType = ContentType.json;
        req.write(
          jsonEncode({
            'uploadId': 'contract-db-proof',
            'crud': [
              {
                'op': 'PUT',
                'table': 'sanctuary_reflections',
                'id': 'contract-db-proof-row',
                'opData': {
                  'space_id': 'space-notes',
                  'author_id': 'maya',
                  'author_name': 'Maya',
                  'body': 'Persisted to refuge_powersync only',
                },
              },
            ],
          }),
        );
        final res = await req.close();
        final body = await utf8.decoder.bind(res).join();
        expect(res.statusCode, 200, reason: body);
      } finally {
        client.close(force: true);
      }

      expect(
        await pgCluster!.countReflection(
          database: 'refuge_powersync',
          id: 'contract-db-proof-row',
        ),
        1,
      );
      expect(
        await pgCluster!.countReflection(
          database: 'refuge_ps',
          id: 'contract-db-proof-row',
        ),
        0,
      );
    },
  );

  test(
    'legacy Dart gateway passes the identical shared contract (fail-closed)',
    () async {
      final serverDir = _resolveRepoDirectory('server', 'bin/server.dart');
      if (serverDir == null) {
        fail(
          'server/bin/server.dart is absent; legacy gateway leg fails closed '
          '(skip is not a pass).',
        );
      }
      final gatewayPort = await _freePort();
      final process = await Process.start(
        'dart',
        ['run', 'bin/server.dart'],
        workingDirectory: serverDir.path,
        environment: {
          ...Platform.environment,
          'PS_JWK_K': _jwkKey,
          'DATABASE_HOST': '127.0.0.1',
          'DATABASE_PORT': '$pgPort',
          'DATABASE_PASSWORD': _testPassword,
          'GATEWAY_PORT': '$gatewayPort',
        },
      );
      final stderrLog = StringBuffer();
      unawaited(process.stdout.drain<void>());
      process.stderr.transform(utf8.decoder).listen(stderrLog.write);
      addTearDown(() async {
        process.kill();
        await process.exitCode.timeout(
          const .new(seconds: 5),
          onTimeout: () => -1,
        );
      });

      final base = Uri.parse('http://127.0.0.1:$gatewayPort/');
      await _waitForHealthz(base, stderrLog);

      await expectBackendContract(
        base,
        tokenFor: (subject) => _loginGateway(base, subject),
        jwtKeyB64Url: _jwkKey,
        writeMode: .legacyCrud,
        idPrefix: 'contract-gw',
      );
    },
  );
}

final class EmbeddedPostgresHarness {
  EmbeddedPostgresHarness._(this._pg, this.port);

  final EmbeddedPostgres _pg;
  final int port;

  static Future<EmbeddedPostgresHarness> start(Directory dataDir) async {
    final instance = await EmbeddedPostgres.start(
      EmbeddedPostgresOptions(
        dataDir: dataDir,
        databaseName: 'refuge_ps',
        transport: const TcpTransport(port: 0, password: _testPassword),
      ),
    );
    final tcp = instance.tcpEndpoint;
    if (tcp == null) {
      await instance.stop(timeout: const .new(seconds: 2));
      throw StateError('EmbeddedPostgres did not expose a TCP endpoint');
    }
    try {
      await _bootstrapDatabases(tcp.port);
    } catch (_) {
      await instance.stop(timeout: const .new(seconds: 2));
      rethrow;
    }
    return EmbeddedPostgresHarness._(instance, tcp.port);
  }

  Future<int> countReflection({
    required String database,
    required String id,
  }) async {
    final conn = await _openPostgres(port: port, database: database);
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

  Future<void> stop() => _pg.stop(timeout: const .new(seconds: 2));
}

Future<pg.Connection> _openPostgres({
  required int port,
  required String database,
}) => pg.Connection.open(
  pg.Endpoint(
    host: '127.0.0.1',
    port: port,
    database: database,
    username: 'postgres',
    password: _testPassword,
  ),
  settings: const pg.ConnectionSettings(sslMode: pg.SslMode.disable),
);

Future<void> _bootstrapDatabases(int port) async {
  final initFile = _resolveRepoFile('infra/postgres/01-init.sql');
  if (initFile == null) {
    throw StateError('infra/postgres/01-init.sql not found');
  }
  final script = initFile.readAsStringSync();
  const connectPowerSync = r'\connect refuge_powersync';
  const connectStorage = r'\connect powersync_storage';
  final psIdx = script.indexOf(connectPowerSync);
  final storageIdx = script.indexOf(connectStorage);
  if (psIdx < 0 || storageIdx <= psIdx) {
    throw StateError('Unexpected \\connect layout in 01-init.sql');
  }
  final clusterSql = script.substring(0, psIdx);
  final refugePowerSyncSql = script.substring(
    psIdx + connectPowerSync.length,
    storageIdx,
  );

  final rootConn = await _openPostgres(port: port, database: 'postgres');
  try {
    await _execStatements(rootConn, clusterSql);
    await rootConn.execute(
      "ALTER ROLE refuge_app WITH PASSWORD '$_testPassword'",
    );
    await rootConn.execute(
      "ALTER ROLE powersync_role WITH PASSWORD '$_testPassword'",
    );
  } finally {
    await rootConn.close();
  }

  final decoyConn = await _openPostgres(port: port, database: 'refuge_ps');
  try {
    await decoyConn.execute('''
CREATE TABLE IF NOT EXISTS public.sanctuary_reflections (
  id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL,
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
)
''');
  } finally {
    await decoyConn.close();
  }

  final appConn = await _openPostgres(port: port, database: 'refuge_powersync');
  try {
    await _execStatements(appConn, refugePowerSyncSql);
    await appConn.execute(
      pg.Sql.named('UPDATE public.app_users SET password_hash = @hash'),
      parameters: {'hash': _pbkdf2Sha256Hash(_testPassword, 'contract-salt')},
    );
  } finally {
    await appConn.close();
  }
}

String _pbkdf2Sha256Hash(String password, String saltText) {
  final salt = utf8.encode(saltText);
  final hmac = Hmac(sha256, utf8.encode(password));
  final firstBlock = Uint8List(salt.length + 4)
    ..setAll(0, salt)
    ..[salt.length + 3] = 1;
  var u = Uint8List.fromList(hmac.convert(firstBlock).bytes);
  final t = Uint8List.fromList(u);
  for (var i = 1; i < 1000; i++) {
    u = Uint8List.fromList(hmac.convert(u).bytes);
    for (var j = 0; j < t.length; j++) {
      t[j] ^= u[j];
    }
  }
  final b64Salt = base64Url.encode(salt).replaceAll('=', '');
  final hexDigest = t.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return 'pbkdf2-sha256\$1000\$$b64Salt\$$hexDigest';
}

Future<void> _execStatements(pg.Connection conn, String sql) async {
  final cleaned = sql
      .split('\n')
      .where((line) => !line.trimLeft().startsWith('--'))
      .join('\n');
  for (final raw in cleaned.split(';')) {
    final stmt = raw.trim();
    if (stmt.isEmpty) continue;
    await conn.execute(stmt);
  }
}

Directory? _resolveRepoDirectory(String relativeDir, String markerFile) {
  for (final prefix in const ['', '../', '../../', '../../../']) {
    final dir = Directory('$prefix$relativeDir');
    if (File('${dir.path}/$markerFile').existsSync()) return dir;
  }
  return null;
}

File? _resolveRepoFile(String relativePath) {
  for (final prefix in const ['', '../', '../../', '../../../']) {
    final file = File('$prefix$relativePath');
    if (file.existsSync()) return file;
  }
  return null;
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<void> _waitForHealthz(Uri base, StringBuffer stderrLog) async {
  final deadline = DateTime.now().add(const .new(seconds: 20));
  while (DateTime.now().isBefore(deadline)) {
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(base.resolve('healthz'))
          .timeout(const .new(seconds: 2));
      final res = await req.close().timeout(const .new(seconds: 2));
      await res.drain<void>();
      if (res.statusCode == 200) return;
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    await Future<void>.delayed(const .new(milliseconds: 250));
  }
  fail('Legacy gateway failed /healthz before timeout. stderr:\n$stderrLog');
}

Future<String> _loginGateway(Uri base, String handle) async {
  final client = HttpClient();
  try {
    final req = await client.postUrl(base.resolve('api/auth/login'));
    req.headers.contentType = ContentType.json;
    req.write(jsonEncode({'handle': handle, 'password': _testPassword}));
    final res = await req.close();
    final raw = await utf8.decoder.bind(res).join();
    if (res.statusCode != 200) {
      fail('Gateway login $handle failed: ${res.statusCode} $raw');
    }
    final decoded = jsonDecode(raw) as Map<String, Object?>;
    return decoded['token']! as String;
  } finally {
    client.close(force: true);
  }
}
