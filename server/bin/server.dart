import 'dart:convert';
import 'dart:io';

import 'package:postgres/postgres.dart';
import 'package:refuge_powersync_gateway/gateway.dart';

Future<void> main(List<String> args) async {
  final key = Platform.environment['PS_JWK_K'] ?? '';
  if (key.isEmpty) {
    stderr.writeln('PS_JWK_K is required');
    exitCode = 1;
    return;
  }
  final host = Platform.environment['DATABASE_HOST'] ?? '127.0.0.1';
  final port = int.parse(Platform.environment['DATABASE_PORT'] ?? '5432');
  final listen = int.parse(Platform.environment['GATEWAY_PORT'] ?? '8081');
  final db = await Connection.open(
    Endpoint(
      host: host,
      port: port,
      database: 'refuge_powersync',
      username: 'refuge_app',
      password: Platform.environment['DATABASE_PASSWORD'] ?? 'demo-only',
    ),
    settings: ConnectionSettings(sslMode: SslMode.disable),
  );
  final server = await HttpServer.bind(InternetAddress.anyIPv4, listen);
  stdout.writeln('gateway listening on $listen');
  await for (final request in server) {
    try {
      await _handle(request, db, key);
    } on OwnershipException catch (error) {
      await _json(request, 403, {'error': error.message});
    } on JwtException catch (error) {
      await _json(request, 401, {'error': error.message});
    } catch (error) {
      await _json(request, 500, {'error': 'gateway failure'});
      stderr.writeln(error);
    }
  }
}

Future<void> _handle(HttpRequest request, Connection db, String key) async {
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
  if (crud != null && (request.method == 'PUT' || request.method == 'DELETE')) {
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
    final existing = await _owner(db, table, id);
    final ownerColumn = _ownerColumn(table);
    if (ownerColumn != null && existing != null && existing != claims.subject) {
      throw OwnershipException('row is owned by someone else');
    }
    final plan = planUpsert(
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
  Connection db, {
  required String table,
  required String id,
  required String subject,
}) async {
  if (_ownerColumn(table) == null && table != 'sanctuary_spaces') {
    throw ArgumentError('unknown table');
  }
  final ownerColumn = _ownerColumn(table);
  final sql = ownerColumn == null
      ? 'DELETE FROM $table WHERE id = @id'
      : 'DELETE FROM $table WHERE id = @id AND $ownerColumn = @subject';
  final result = await db.execute(
    Sql.named(sql),
    parameters: {'id': id, 'subject': subject},
  );
  if (ownerColumn != null && result.affectedRows == 0) {
    final existing = await _owner(db, table, id);
    if (existing != null)
      throw const OwnershipException('row is owned by someone else');
  }
  await _json(request, 200, {'applied': result.affectedRows});
}

Future<String?> _owner(Connection db, String table, String id) async {
  final column = _ownerColumn(table);
  if (column == null) return null;
  final rows = await db.execute(
    Sql.named('SELECT $column FROM $table WHERE id = @id'),
    parameters: {'id': id},
  );
  if (rows.isEmpty) return null;
  return rows.first[0] as String?;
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
  final text = await utf8.decoder.bind(request).join();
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
  request.response.statusCode = status;
  request.response.headers.contentType = ContentType.json;
  request.response.write(jsonEncode(body));
  await request.response.close();
}
