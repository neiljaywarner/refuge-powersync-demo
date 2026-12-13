import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:postgres/postgres.dart';
import 'package:refuge_powersync_gateway/gateway.dart';

/// Postgres port from `DATABASE_PORT`. Unset and blank both mean 5432.
int gatewayDatabasePort(String? raw) =>
    raw == null || raw.trim().isEmpty ? 5432 : int.parse(raw);

/// Password from `DATABASE_PASSWORD`. A blank value is missing.
///
/// `demo-only` is used only for a local host when `CRUD_ALLOW_DEMO_PASSWORD`
/// is exactly `true`. An exported empty password does not become `demo-only`.
String gatewayDatabasePassword({
  required String? password,
  required String? allowDemo,
  required String host,
}) {
  if (password != null && password.isNotEmpty) return password;
  final local = host == 'localhost' || host == '127.0.0.1' || host == '::1';
  if (allowDemo == 'true' && local) return 'demo-only';
  throw StateError('DATABASE_PASSWORD is required');
}

const _maxBodyBytes = 64 * 1024;
const _bodyReadTimeout = Duration(seconds: 10);

class _PayloadTooLargeException implements Exception {
  const _PayloadTooLargeException();
}

Future<void> main(List<String> args) async {
  final key = Platform.environment['PS_JWK_K'] ?? '';
  if (key.isEmpty) {
    stderr.writeln('PS_JWK_K is required');
    exitCode = 1;
    return;
  }
  final host = Platform.environment['DATABASE_HOST'] ?? '127.0.0.1';
  final port = gatewayDatabasePort(Platform.environment['DATABASE_PORT']);
  final String password;
  try {
    password = gatewayDatabasePassword(
      password: Platform.environment['DATABASE_PASSWORD'],
      allowDemo: Platform.environment['CRUD_ALLOW_DEMO_PASSWORD'],
      host: host,
    );
  } on StateError catch (error) {
    stderr.writeln(error.message);
    exitCode = 1;
    return;
  }
  final listen = int.parse(Platform.environment['GATEWAY_PORT'] ?? '8081');
  final db = Pool<void>.withEndpoints([
    Endpoint(
      host: host,
      port: port,
      database: 'refuge_powersync',
      username: 'refuge_app',
      password: password,
    ),
  ], settings: PoolSettings(maxConnectionCount: 4, sslMode: SslMode.disable));
  final server = await HttpServer.bind(InternetAddress.anyIPv4, listen);
  stdout.writeln('gateway listening on $listen');
  final done = Completer<void>();
  server.listen(
    (request) => unawaited(_handleSafe(request, db, key)),
    onDone: done.complete,
  );
  await done.future;
  await db.close();
}

Future<void> _handleSafe(HttpRequest request, Pool<void> db, String key) async {
  try {
    await _handle(request, db, key);
  } on OwnershipException catch (error) {
    await _json(request, 403, {'error': error.message});
  } on JwtException catch (error) {
    await _json(request, 401, {'error': error.message});
  } on _PayloadTooLargeException {
    await _json(request, 413, {'error': 'payload too large'});
  } on TimeoutException {
    await _json(request, 408, {'error': 'request body timeout'});
  } on FormatException catch (error) {
    await _json(request, 400, {'error': error.message});
  } on ArgumentError catch (error) {
    await _json(request, 400, {'error': error.message.toString()});
  } catch (error) {
    await _json(request, 500, {'error': 'gateway failure'});
    stderr.writeln(error);
  }
}

Future<void> _handle(HttpRequest request, Pool<void> db, String key) async {
  final path = request.uri.path;
  if (request.method == 'GET' && path == '/healthz') {
    await db.execute('SELECT 1');
    await _json(request, 200, {'status': 'ok'});
    return;
  }
  if (request.method == 'POST' && path == '/api/auth/login') {
    final body = await _readJson(request);
    final handle = body['handle'];
    final password = body['password'];
    if (handle is! String || password is! String) {
      await _json(request, 400, {'error': 'handle and password are required'});
      return;
    }
    final rows = await db.execute(
      Sql.named(
        'SELECT id, password_hash FROM app_users WHERE handle = @handle',
      ),
      parameters: {'handle': handle},
    );
    if (rows.isEmpty || !verifyPassword(password, rows.first[1]! as String)) {
      await _json(request, 401, {'error': 'invalid login'});
      return;
    }
    final id = rows.first[0]! as String;
    await _json(request, 200, {
      'token': signJwt(subject: id, keyB64Url: key),
      'user': {'id': id, 'handle': handle},
    });
    return;
  }
  final crud = RegExp(r'^/api/crud/([a-z_]+)/([^/]+)$').firstMatch(path);
  if (crud != null &&
      (request.method == 'PUT' ||
          request.method == 'PATCH' ||
          request.method == 'DELETE')) {
    final claims = verifyJwt(token: _bearer(request), keyB64Url: key);
    final table = crud.group(1)!;
    final id = Uri.decodeComponent(crud.group(2)!);
    if (request.method == 'DELETE') {
      await _delete(request, db, table: table, id: id, subject: claims.subject);
      return;
    }
    final body = await _readJson(request);
    final values = <String, Object?>{
      for (final entry in body.entries)
        if (entry.key != 'id') entry.key: entry.value,
    };
    final state = await _rowState(db, table, id);
    final ownerColumn = _ownerColumn(table);
    if (ownerColumn != null && state.exists && state.owner != claims.subject) {
      throw const OwnershipException('row is owned by someone else');
    }
    final fullRow = isFullRow(table, values);
    if (request.method == 'PUT' && !fullRow && !state.exists) {
      throw ArgumentError('missing required fields for insert');
    }
    final plan = (request.method == 'PATCH' || !fullRow)
        ? planPatch(
            table: table,
            id: id,
            subject: claims.subject,
            values: values,
          )
        : planUpsert(
            table: table,
            id: id,
            subject: claims.subject,
            values: values,
          );
    final result = await db.execute(
      Sql.named(plan.sql),
      parameters: plan.parameters,
    );
    await _json(request, 200, {'applied': result.affectedRows == 0 ? 0 : 1});
    return;
  }
  await _json(request, 404, {'error': 'not found'});
}

Future<void> _delete(
  HttpRequest request,
  Pool<void> db, {
  required String table,
  required String id,
  required String subject,
}) async {
  final ownerColumn = _ownerColumn(table);
  final sql = ownerColumn == null
      ? 'DELETE FROM $table WHERE id = @id'
      : 'DELETE FROM $table WHERE id = @id AND $ownerColumn = @subject';
  final result = await db.execute(
    Sql.named(sql),
    parameters: {'id': id, 'subject': subject},
  );
  if (ownerColumn != null && result.affectedRows == 0) {
    final state = await _rowState(db, table, id);
    if (state.exists) {
      throw const OwnershipException('row is owned by someone else');
    }
  }
  await _json(request, 200, {'applied': result.affectedRows});
}

Future<({bool exists, String? owner})> _rowState(
  Pool<void> db,
  String table,
  String id,
) async {
  final column = _ownerColumn(table);
  final selectColumn = column ?? 'id';
  final rows = await db.execute(
    Sql.named('SELECT $selectColumn FROM $table WHERE id = @id'),
    parameters: {'id': id},
  );
  if (rows.isEmpty) return (exists: false, owner: null);
  return (
    exists: true,
    owner: column == null ? null : rows.first[0] as String?,
  );
}

String? _ownerColumn(String table) {
  return switch (table) {
    'sanctuary_reflections' || 'sanctuary_comments' => 'author_id',
    'direct_messages' => 'sender_id',
    'sanctuary_spaces' => null,
    _ => throw ArgumentError('unknown table'),
  };
}

String _bearer(HttpRequest request) {
  final header = request.headers.value(HttpHeaders.authorizationHeader) ?? '';
  if (!header.startsWith('Bearer ')) throw const JwtException('missing token');
  return header.substring('Bearer '.length);
}

Future<Map<String, Object?>> _readJson(HttpRequest request) async {
  if (request.contentLength > _maxBodyBytes) {
    throw const _PayloadTooLargeException();
  }
  final text = await () async {
    final builder = BytesBuilder(copy: false);
    await for (final chunk in request) {
      if (builder.length + chunk.length > _maxBodyBytes) {
        throw const _PayloadTooLargeException();
      }
      builder.add(chunk);
    }
    return utf8.decode(builder.takeBytes());
  }().timeout(_bodyReadTimeout);
  if (text.isEmpty) return {};
  final decoded = jsonDecode(text);
  if (decoded is! Map) throw const FormatException('json object required');
  return decoded.map((key, value) => MapEntry(key.toString(), value));
}

Future<void> _json(
  HttpRequest request,
  int status,
  Map<String, Object?> body,
) async {
  try {
    request.response.statusCode = status;
    request.response.headers.contentType = ContentType.json;
    request.response.write(jsonEncode(body));
    await request.response.close();
  } catch (_) {}
}
