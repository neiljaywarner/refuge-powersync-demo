import 'dart:convert';
import 'dart:io';
import 'dart:math';

const _image = 'journeyapps/powersync-service:latest';
const _reflectionId = 'reflection-roundtrip';
const _dmId = 'dm-roundtrip';

Future<void> main() async {
  final feature = await File(
    'features/powersync_roundtrip.feature',
  ).readAsString();
  const required = [
    'Maya writes a reflection',
    'the same id is written again',
    'Postgres still has one row',
    'Alex can see that reflection through PowerSync',
    'Alex cannot see a direct message between Maya and Jordan',
  ];
  for (final line in required) {
    if (!feature.contains(line)) {
      stderr.writeln('feature is missing: $line');
      exitCode = 1;
      return;
    }
  }
  if (!await _exists('docker')) {
    stderr.writeln(
      'SKIPPED: Docker is not on PATH, so the PowerSync roundtrip did not run. '
      'This is not a passing proof.',
    );
    exitCode = 2;
    return;
  }
  final pull = await _run('docker', [
    'pull',
    _image,
  ], timeout: const Duration(minutes: 8));
  if (pull.code != 0) {
    stderr.writeln(
      'SKIPPED: $_image is not pullable (exit ${pull.code}). '
      'This is not a passing proof.',
    );
    stderr.writeln(pull.err);
    exitCode = 2;
    return;
  }

  final project = 'refuge_ps_ci_$pid';
  final pgPort = await _freePort();
  final psPort = await _freePort();
  final gatewayPort = await _freePort();
  final key = _b64(List<int>.generate(32, (_) => Random.secure().nextInt(256)));
  final env = {
    ...Platform.environment,
    'PS_JWK_K': key,
    'POSTGRES_PORT': '$pgPort',
    'PS_HOST_PORT': '$psPort',
  };
  Process? gateway;
  try {
    final up = await _run(
      'docker',
      ['compose', '-p', project, '-f', 'infra/compose.yaml', 'up', '-d'],
      env: env,
      timeout: const Duration(minutes: 4),
    );
    if (up.code != 0) {
      stderr.writeln(up.out);
      stderr.writeln(up.err);
      exitCode = 1;
      return;
    }
    if (!await _waitHealthy(project, env)) {
      stderr.writeln('Postgres or PowerSync did not become healthy.');
      final logs = await _run('docker', [
        'compose',
        '-p',
        project,
        '-f',
        'infra/compose.yaml',
        'logs',
        '--tail',
        '80',
      ], env: env);
      stderr.writeln(logs.out);
      stderr.writeln(logs.err);
      exitCode = 1;
      return;
    }
    gateway = await Process.start(
      'dart',
      ['run', 'bin/main.dart'],
      workingDirectory: 'serverpod/refuge_ps_server',
      environment: {
        ...Platform.environment,
        'PS_JWK_K': key,
        'DATABASE_HOST': '127.0.0.1',
        'DATABASE_PORT': '$pgPort',
        'DATABASE_PASSWORD': 'demo-only',
        'GATEWAY_PORT': '$gatewayPort',
      },
    );
    gateway.stdout.listen((_) {});
    gateway.stderr.listen(stderr.add);
    final base = 'http://127.0.0.1:$gatewayPort';
    if (!await _waitHttp('$base/healthz')) {
      stderr.writeln('Gateway health check failed.');
      exitCode = 1;
      return;
    }
    final maya = await _login(base, 'maya');
    final alex = await _login(base, 'alex');
    if (alex.isEmpty) {
      throw StateError('alex login returned an empty token');
    }
    await _put(base, maya, 'sanctuary_reflections', _reflectionId, {
      'space_id': 'space-notes',
      'author_id': 'maya',
      'author_name': 'Maya',
      'body': 'A quiet note',
    });
    await _put(base, maya, 'sanctuary_reflections', _reflectionId, {
      'space_id': 'space-notes',
      'author_id': 'maya',
      'author_name': 'Maya',
      'body': 'A quiet note',
    });
    final count = await _psql(
      project,
      env,
      "SELECT count(*) FROM sanctuary_reflections WHERE id = '$_reflectionId'",
    );
    if (count.trim() != '1') {
      stderr.writeln('Expected one reflection row, got ${count.trim()}.');
      exitCode = 1;
      return;
    }
    await _put(base, maya, 'direct_messages', _dmId, {
      'sender_id': 'maya',
      'recipient_id': 'jordan',
      'sender_name': 'Maya',
      'body': 'Just between us',
    });
    final mayaSynced = await _waitForSync(
      psPort,
      maya,
      requireAll: {
        'sanctuary_reflections:$_reflectionId',
        'direct_messages:$_dmId',
      },
    );
    if (!mayaSynced.contains('sanctuary_reflections:$_reflectionId') ||
        !mayaSynced.contains('direct_messages:$_dmId')) {
      stderr.writeln(
        'PowerSync did not replicate Maya rows via /sync/stream: $mayaSynced',
      );
      exitCode = 1;
      return;
    }
    final alexSynced = await _waitForSync(
      psPort,
      alex,
      requireAll: {'sanctuary_reflections:$_reflectionId'},
    );
    if (!alexSynced.contains('sanctuary_reflections:$_reflectionId')) {
      stderr.writeln(
        'Alex authenticated /sync/stream did not receive the reflection.',
      );
      exitCode = 1;
      return;
    }
    final alexDms = alexSynced
        .where((entry) => entry.startsWith('direct_messages:'))
        .toList();
    if (alexDms.isNotEmpty) {
      stderr.writeln(
        'Alex authenticated /sync/stream leaked private messages: $alexDms',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln(
      'powersync-roundtrip: one reflection row, synced to Alex, private message hidden',
    );
    await _psql(
      project,
      env,
      'CREATE DATABASE refuge_ps OWNER postgres;',
      database: 'postgres',
    );
    await _psql(
      project,
      env,
      'CREATE TABLE IF NOT EXISTS public.sanctuary_reflections ('
      'id TEXT PRIMARY KEY, '
      'space_id TEXT NOT NULL, '
      'author_id TEXT NOT NULL, '
      'author_name TEXT NOT NULL, '
      'body TEXT NOT NULL, '
      'created_at TIMESTAMPTZ NOT NULL DEFAULT now()'
      ');',
      database: 'refuge_ps',
    );
    final serverpodPubGet = await _run(
      'dart',
      ['pub', 'get'],
      workingDirectory: 'serverpod',
      timeout: const Duration(minutes: 4),
    );
    if (serverpodPubGet.code != 0) {
      stderr.writeln('serverpod dart pub get failed:');
      stderr.writeln(serverpodPubGet.out);
      stderr.writeln(serverpodPubGet.err);
      exitCode = 1;
      return;
    }
    final serverpodVerify = await _run(
      'dart',
      ['run', 'bin/verify_serverpod_sync.dart'],
      workingDirectory: 'serverpod/contract_test',
      env: {
        ...Platform.environment,
        'PS_JWK_K': key,
        'DATABASE_HOST': '127.0.0.1',
        'DATABASE_PORT': '$pgPort',
        'DATABASE_PASSWORD': 'demo-only',
        'CRUD_ALLOW_DEMO_PASSWORD': 'true',
        'POSTGRES_USER': 'postgres',
        'POSTGRES_PASSWORD': 'demo-only',
        'PS_HOST_PORT': '$psPort',
      },
      timeout: const Duration(minutes: 4),
    );
    stdout.write(serverpodVerify.out);
    stderr.write(serverpodVerify.err);
    if (serverpodVerify.code != 0) {
      stderr.writeln(
        'serverpod-powersync-roundtrip failed with exit ${serverpodVerify.code}.',
      );
      exitCode = 1;
      return;
    }
  } finally {
    gateway?.kill();
    await _run('docker', [
      'compose',
      '-p',
      project,
      '-f',
      'infra/compose.yaml',
      'down',
      '-v',
      '--remove-orphans',
    ], env: env);
  }
}

Future<bool> _waitHealthy(String project, Map<String, String> env) async {
  final deadline = DateTime.now().add(const Duration(minutes: 3));
  while (DateTime.now().isBefore(deadline)) {
    final psql = await _run('docker', [
      'compose',
      '-p',
      project,
      '-f',
      'infra/compose.yaml',
      'exec',
      '-T',
      'postgres',
      'psql',
      '-U',
      'postgres',
      '-d',
      'postgres',
      '-tAc',
      'SHOW wal_level',
    ], env: env);
    final live = await _run('docker', [
      'compose',
      '-p',
      project,
      '-f',
      'infra/compose.yaml',
      'exec',
      '-T',
      'powersync',
      'node',
      '-e',
      "fetch('http://127.0.0.1:8080/probes/liveness').then((r) => process.exit(r.ok ? 0 : 1)).catch(() => process.exit(1))",
    ], env: env);
    if (psql.code == 0 && psql.out.trim() == 'logical' && live.code == 0) {
      return true;
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  return false;
}

Future<String> _login(String base, String handle) async {
  final response = await _post('$base/api/auth/login', {
    'handle': handle,
    'password': 'demo-only',
  });
  if (response.statusCode != 200) {
    throw StateError(
      'login $handle failed: ${response.statusCode} ${response.body}',
    );
  }
  final token = (jsonDecode(response.body) as Map)['token'];
  if (token is! String || token.isEmpty) {
    throw StateError('login missing token');
  }
  return token;
}

Future<void> _put(
  String base,
  String token,
  String table,
  String id,
  Map<String, Object?> body,
) async {
  final response = await _putJson('$base/api/crud/$table/$id', token, body);
  if (response.statusCode != 200) {
    throw StateError(
      'put $table/$id failed: ${response.statusCode} ${response.body}',
    );
  }
}

Future<String> _psql(
  String project,
  Map<String, String> env,
  String sql, {
  String database = 'refuge_powersync',
}) async {
  final result = await _run('docker', [
    'compose',
    '-p',
    project,
    '-f',
    'infra/compose.yaml',
    'exec',
    '-T',
    'postgres',
    'psql',
    '-U',
    'postgres',
    '-d',
    database,
    '-tAc',
    sql,
  ], env: env);
  if (result.code != 0) {
    throw StateError(result.err);
  }
  return result.out;
}

Future<Set<String>> _waitForSync(
  int psPort,
  String token, {
  required Set<String> requireAll,
}) async {
  final deadline = DateTime.now().add(const Duration(minutes: 2));
  var lastSeen = <String>{};
  while (DateTime.now().isBefore(deadline)) {
    try {
      final seen = await _syncOnce(psPort, token);
      lastSeen = seen;
      if (requireAll.every(seen.contains)) return seen;
    } on _AuthSyncException {
      rethrow;
    } catch (error) {
      stderr.writeln('sync stream poll retry: $error');
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  return lastSeen;
}

class _AuthSyncException implements Exception {
  const _AuthSyncException(this.message);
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
          throw _AuthSyncException(message);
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
    }().timeout(const Duration(seconds: 15));
  } finally {
    client.close(force: true);
  }
}

Future<bool> _waitHttp(String url) async {
  final deadline = DateTime.now().add(const Duration(seconds: 30));
  while (DateTime.now().isBefore(deadline)) {
    final client = HttpClient();
    try {
      return await () async {
        final request = await client.getUrl(Uri.parse(url));
        final response = await request.close();
        await response.drain<void>();
        return response.statusCode == 200;
      }().timeout(const Duration(seconds: 2));
    } catch (_) {
    } finally {
      client.close(force: true);
    }
    await Future<void>.delayed(const Duration(milliseconds: 400));
  }
  return false;
}

Future<_Http> _post(String url, Map<String, Object?> body) async {
  final client = HttpClient();
  try {
    return await () async {
      final request = await client.postUrl(Uri.parse(url));
      request.headers.contentType = ContentType.json;
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return _Http(response.statusCode, text);
    }().timeout(const Duration(seconds: 15));
  } finally {
    client.close(force: true);
  }
}

Future<_Http> _putJson(
  String url,
  String token,
  Map<String, Object?> body,
) async {
  final client = HttpClient();
  try {
    return await () async {
      final request = await client.putUrl(Uri.parse(url));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
      request.write(jsonEncode(body));
      final response = await request.close();
      final text = await response.transform(utf8.decoder).join();
      return _Http(response.statusCode, text);
    }().timeout(const Duration(seconds: 15));
  } finally {
    client.close(force: true);
  }
}

Future<bool> _exists(String name) async {
  final result = await _run('which', [name]);
  return result.code == 0;
}

Future<int> _freePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

class _Http {
  const _Http(this.statusCode, this.body);
  final int statusCode;
  final String body;
}

class _Done {
  const _Done(this.code, this.out, this.err);
  final int code;
  final String out;
  final String err;
}

Future<_Done> _run(
  String executable,
  List<String> args, {
  Map<String, String>? env,
  String? workingDirectory,
  Duration timeout = const Duration(minutes: 2),
}) async {
  final process = await Process.start(
    executable,
    args,
    environment: env,
    workingDirectory: workingDirectory,
    runInShell: false,
  );
  final out = StringBuffer();
  final err = StringBuffer();
  final outDone = process.stdout
      .transform(utf8.decoder)
      .listen(out.write)
      .asFuture<void>();
  final errDone = process.stderr
      .transform(utf8.decoder)
      .listen(err.write)
      .asFuture<void>();
  var code = -1;
  try {
    code = await process.exitCode.timeout(timeout);
  } on Exception {
    process.kill();
  }
  await outDone;
  await errDone;
  return _Done(code, out.toString(), err.toString());
}
