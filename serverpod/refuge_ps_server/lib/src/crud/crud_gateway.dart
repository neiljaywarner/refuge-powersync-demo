import 'dart:convert';
import 'dart:typed_data';

import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod/serverpod.dart';

import 'powersync_bearer.dart';

const _columns = {
  'sanctuary_spaces': ['id', 'slug', 'title', 'description', 'sort_order'],
  'sanctuary_reflections': [
    'id',
    'space_id',
    'author_id',
    'author_name',
    'body',
  ],
  'sanctuary_comments': [
    'id',
    'reflection_id',
    'parent_comment_id',
    'author_id',
    'author_name',
    'body',
  ],
  'direct_messages': ['id', 'sender_id', 'recipient_id', 'sender_name', 'body'],
};

const _required = {
  'sanctuary_spaces': ['slug', 'title', 'description', 'sort_order'],
  'sanctuary_reflections': ['space_id', 'author_id', 'author_name', 'body'],
  'sanctuary_comments': ['reflection_id', 'author_id', 'author_name', 'body'],
  'direct_messages': ['sender_id', 'recipient_id', 'sender_name', 'body'],
};

/// Tables a client may write. Anything else is rejected.
final allowedTables = Set<String>.unmodifiable(_columns.keys);

/// Runs one statement or returns rows. Table names stay on the allowlist.
abstract interface class CrudSql {
  /// Executes [sql] and returns the affected-row count.
  Future<int> execute(String sql, Map<String, Object?> parameters);

  /// Runs a query and returns each row as column values.
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  );
}

/// [CrudSql] backed by the Serverpod session database.
final class SessionCrudSql implements CrudSql {
  /// Creates an executor for [session].
  SessionCrudSql(this._session);

  final Session _session;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) =>
      _session.db.unsafeExecute(sql, parameters: _parameters(parameters));

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final result = await _session.db.unsafeQuery(
      sql,
      parameters: _parameters(parameters),
    );
    return [for (final row in result) row.toList()];
  }
}

QueryParameters? _parameters(Map<String, Object?> parameters) =>
    parameters.isEmpty ? null : QueryParameters.named(parameters);

/// Where CRUD writes. This is the PowerSync publication database.
final class CrudDatabaseTarget {
  /// Creates a target. [password] is the gateway's `DATABASE_PASSWORD`.
  const CrudDatabaseTarget({
    required this.host,
    required this.port,
    required this.database,
    required this.username,
    required this.password,
  });

  /// Postgres host.
  final String host;

  /// Postgres port.
  final int port;

  /// Database that holds the `powersync` publication.
  final String database;

  /// Role that owns the sanctuary tables.
  final String username;

  /// Login password. Omitted from [toString].
  final String password;

  @override
  String toString() => 'CrudDatabaseTarget($host:$port/$database as $username)';
}

/// The same database the gateway and `PS_DATA_SOURCE_URI` use.
///
/// Host, port, and password follow `DATABASE_HOST`, `DATABASE_PORT`, and
/// `DATABASE_PASSWORD`. The database name stays `refuge_powersync`.
CrudDatabaseTarget crudDatabaseTarget(Map<String, String> environment) {
  final rawPort = environment['DATABASE_PORT'];
  return CrudDatabaseTarget(
    host: _text(environment['DATABASE_HOST'], '127.0.0.1'),
    port: rawPort == null || rawPort.isEmpty ? 5432 : int.parse(rawPort),
    database: 'refuge_powersync',
    username: 'refuge_app',
    password: environment['DATABASE_PASSWORD'] ?? 'demo-only',
  );
}

String _text(String? value, String fallback) =>
    value == null || value.isEmpty ? fallback : value;

PostgresCrudSql? _publicationSql;

/// Opens one pool to [target] and reuses it for later calls.
Future<CrudSql> connectCrudDatabase(CrudDatabaseTarget target) async {
  final existing = _publicationSql;
  if (existing != null) return existing;
  final pool = pg.Pool.withEndpoints(
    [
      pg.Endpoint(
        host: target.host,
        port: target.port,
        database: target.database,
        username: target.username,
        password: target.password,
      ),
    ],
    settings: pg.PoolSettings(
      maxConnectionCount: 4,
      sslMode: pg.SslMode.disable,
    ),
  );
  final sql = PostgresCrudSql(pool);
  _publicationSql = sql;
  return sql;
}

/// [CrudSql] for the PowerSync publication database.
final class PostgresCrudSql implements CrudSql {
  /// Creates an executor for [pool].
  PostgresCrudSql(this._pool);

  final pg.Pool<void> _pool;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    final result = await _run(sql, parameters);
    return result.affectedRows;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final result = await _run(sql, parameters);
    return [for (final row in result) row.toList()];
  }

  Future<pg.Result> _run(String sql, Map<String, Object?> parameters) async {
    try {
      return await _pool.execute(
        parameters.isEmpty ? sql : pg.Sql.named(sql),
        parameters: parameters.isEmpty ? null : parameters,
      );
    } on pg.ServerException catch (error) {
      if (error.code == '23503') {
        throw DatabaseForeignKeyViolationException(
          error.message,
          code: error.code,
        );
      }
      rethrow;
    }
  }
}

/// Thrown when the caller does not own the row.
final class OwnershipException implements Exception {
  /// Creates an ownership error.
  const OwnershipException(this.message);

  /// Short reason, safe to return to the client.
  final String message;

  @override
  String toString() => 'OwnershipException: $message';
}

/// SQL plus named parameters.
final class CrudPlan {
  /// Creates a plan.
  const CrudPlan(this.sql, this.parameters);

  /// Statement using `@name` parameters.
  final String sql;

  /// Parameter values.
  final Map<String, Object?> parameters;
}

/// HTTP status and JSON body for one CRUD call.
final class CrudHttpResult {
  /// Creates a response.
  const CrudHttpResult(this.status, this.body);

  /// HTTP status code.
  final int status;

  /// JSON object.
  final Map<String, Object?> body;
}

/// Owner column for [table], or null when the table has none.
String? ownerColumn(String table) => switch (table) {
  'sanctuary_reflections' || 'sanctuary_comments' => 'author_id',
  'direct_messages' => 'sender_id',
  'sanctuary_spaces' => null,
  _ => throw ArgumentError('unknown table'),
};

/// Returns true when [values] includes every non-null column needed to insert.
bool isFullRow(String table, Map<String, Object?> values) {
  final required = _required[table] ?? (throw ArgumentError('unknown table'));
  return required.every((column) => values[column] != null);
}

/// Builds an idempotent upsert. The table name must be on the allowlist.
CrudPlan planUpsert({
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) {
  final columns = _columns[table] ?? (throw ArgumentError('unknown table'));
  final owner = ownerColumn(table);
  if (owner != null && values[owner] != subject) {
    throw OwnershipException('$owner must match the caller');
  }
  final parameters = <String, Object?>{'id': id};
  if (owner != null) parameters['subject'] = subject;
  final names = <String>[];
  final holders = <String>[];
  final updates = <String>[];
  for (final column in columns) {
    if (column == 'id') continue;
    names.add(column);
    holders.add('@$column');
    parameters[column] = values[column];
    updates.add('$column = EXCLUDED.$column');
  }
  final ownerGuard = owner == null ? '' : ' WHERE $table.$owner = @subject';
  final sql =
      '''
INSERT INTO $table (id, ${names.join(', ')})
VALUES (@id, ${holders.join(', ')})
ON CONFLICT (id) DO UPDATE SET ${updates.join(', ')}$ownerGuard
''';
  return CrudPlan(sql, parameters);
}

/// Builds a partial update that preserves omitted NOT NULL columns.
CrudPlan planPatch({
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) {
  final columns = _columns[table] ?? (throw ArgumentError('unknown table'));
  final owner = ownerColumn(table);
  if (owner != null && values.containsKey(owner) && values[owner] != subject) {
    throw OwnershipException('$owner must match the caller');
  }
  final parameters = <String, Object?>{'id': id};
  if (owner != null) parameters['subject'] = subject;
  final sets = <String>[];
  for (final column in columns) {
    if (column == 'id' || column == owner) continue;
    if (!values.containsKey(column)) continue;
    parameters[column] = values[column];
    sets.add('$column = @$column');
  }
  if (sets.isEmpty) throw ArgumentError('no fields to update');
  final ownerGuard = owner == null ? '' : ' AND $table.$owner = @subject';
  return CrudPlan(
    'UPDATE $table SET ${sets.join(', ')} WHERE id = @id$ownerGuard',
    parameters,
  );
}

/// Builds a delete that matches the caller's row when the table has an owner.
CrudPlan planDelete({
  required String table,
  required String id,
  required String subject,
}) {
  final owner = ownerColumn(table);
  final parameters = <String, Object?>{'id': id};
  if (owner == null) {
    return CrudPlan('DELETE FROM $table WHERE id = @id', parameters);
  }
  parameters['subject'] = subject;
  return CrudPlan(
    'DELETE FROM $table WHERE id = @id AND $owner = @subject',
    parameters,
  );
}

/// Additive sanctuary DDL compiled into the server. CRUD does not read `sql/`
/// from the working directory or the runtime image.
const _sanctuaryCrudSql = '''
-- Additive sanctuary tables for the Serverpod CRUD upload.
-- Safe to run more than once. Does not alter infra/postgres/01-init.sql.

CREATE TABLE IF NOT EXISTS sanctuary_spaces (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sanctuary_reflections (
  id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL REFERENCES sanctuary_spaces (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS sanctuary_comments (
  id TEXT PRIMARY KEY,
  reflection_id TEXT NOT NULL REFERENCES sanctuary_reflections (id),
  parent_comment_id TEXT REFERENCES sanctuary_comments (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS direct_messages (
  id TEXT PRIMARY KEY,
  sender_id TEXT NOT NULL,
  recipient_id TEXT NOT NULL,
  sender_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);
''';

/// Returns the additive sanctuary schema. The checked-in `sql/` script matches
/// this string; the running server does not open that file.
String loadSanctuarySchema() => _sanctuaryCrudSql;

/// Creates the sanctuary tables when they are not already present.
Future<void> ensureSanctuaryTables(CrudSql database) async {
  for (final statement in _statements(loadSanctuarySchema())) {
    await database.execute(statement, const {});
  }
}

/// Largest CRUD body, matching the gateway's read limit.
const crudMaxBodyBytes = 64 * 1024;

/// Thrown when a CRUD body grows past [crudMaxBodyBytes] while it is read.
final class PayloadTooLargeException implements Exception {
  /// Creates the limit error.
  const PayloadTooLargeException();
}

/// Collects [chunks] until [crudMaxBodyBytes]. The chunk that crosses the
/// limit is not kept, and later chunks are not pulled.
Future<String> readCrudBody(Stream<List<int>> chunks) async {
  final builder = BytesBuilder(copy: false);
  await for (final chunk in chunks) {
    if (builder.length + chunk.length > crudMaxBodyBytes) {
      throw const PayloadTooLargeException();
    }
    builder.add(chunk);
  }
  return utf8.decode(builder.takeBytes());
}

/// Checks the bearer token before [readBody], then applies the CRUD call.
///
/// `DELETE` does not read a body. An oversized body is 413 and runs no SQL.
Future<CrudHttpResult> receiveCrud({
  required CrudSql database,
  required String method,
  required String path,
  required String? authorization,
  required Future<String> Function() readBody,
  required String jwtKeyB64Url,
  PowerSyncBearerVerifier verifier = const Hs256PowerSyncBearer(),
  DateTime? now,
}) async {
  try {
    verifier.verify(
      token: _bearer(authorization),
      keyB64Url: jwtKeyB64Url,
      now: now,
    );
  } on JwtException catch (error) {
    return CrudHttpResult(401, {'error': error.message});
  }
  final String rawBody;
  if (method == 'DELETE') {
    rawBody = '';
  } else {
    try {
      rawBody = await readBody();
    } on PayloadTooLargeException {
      return const CrudHttpResult(413, {'error': 'payload too large'});
    } on MaxBodySizeExceeded {
      return const CrudHttpResult(413, {'error': 'payload too large'});
    } on FormatException catch (error) {
      return CrudHttpResult(400, {'error': error.message});
    }
  }
  return applyCrud(
    database: database,
    method: method,
    path: path,
    authorization: authorization,
    rawBody: rawBody,
    jwtKeyB64Url: jwtKeyB64Url,
    verifier: verifier,
    now: now,
  );
}

/// Handles `PUT`, `PATCH`, and `DELETE` `/api/crud/{table}/{id}`.
Future<CrudHttpResult> applyCrud({
  required CrudSql database,
  required String method,
  required String path,
  required String? authorization,
  required String rawBody,
  required String jwtKeyB64Url,
  PowerSyncBearerVerifier verifier = const Hs256PowerSyncBearer(),
  DateTime? now,
}) async {
  final match = RegExp(r'^/api/crud/([a-z_]+)/([^/]+)$').firstMatch(path);
  if (match == null || !_writes.contains(method)) {
    return const CrudHttpResult(404, {'error': 'not found'});
  }
  final PowerSyncClaims claims;
  try {
    claims = verifier.verify(
      token: _bearer(authorization),
      keyB64Url: jwtKeyB64Url,
      now: now,
    );
  } on JwtException catch (error) {
    return CrudHttpResult(401, {'error': error.message});
  }
  final table = match.group(1);
  final rawId = match.group(2);
  if (table == null || rawId == null) {
    return const CrudHttpResult(404, {'error': 'not found'});
  }
  final id = Uri.decodeComponent(rawId);
  try {
    if (!_columns.containsKey(table)) throw ArgumentError('unknown table');
    final values = method == 'DELETE' ? null : _values(rawBody);
    await ensureSanctuaryTables(database);
    if (values == null) {
      return await _delete(
        database,
        table: table,
        id: id,
        subject: claims.subject,
      );
    }
    return await _write(
      database,
      method: method,
      table: table,
      id: id,
      subject: claims.subject,
      values: values,
    );
  } on OwnershipException catch (error) {
    return CrudHttpResult(403, {'error': error.message});
  } on FormatException catch (error) {
    return CrudHttpResult(400, {'error': error.message});
  } on ArgumentError catch (error) {
    return CrudHttpResult(400, {'error': '${error.message}'});
  }
}

const _writes = {'PUT', 'PATCH', 'DELETE'};

Future<CrudHttpResult> _write(
  CrudSql database, {
  required String method,
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) async {
  final state = await _rowState(database, table, id);
  final owner = ownerColumn(table);
  if (owner != null && state.exists && state.owner != subject) {
    throw const OwnershipException('row is owned by someone else');
  }
  final full = isFullRow(table, values);
  if (method == 'PUT' && !full && !state.exists) {
    throw ArgumentError('missing required fields for insert');
  }
  final plan = (method == 'PATCH' || !full)
      ? planPatch(table: table, id: id, subject: subject, values: values)
      : planUpsert(table: table, id: id, subject: subject, values: values);
  final affected = await database.execute(plan.sql, plan.parameters);
  return CrudHttpResult(200, {'applied': affected == 0 ? 0 : 1});
}

Future<CrudHttpResult> _delete(
  CrudSql database, {
  required String table,
  required String id,
  required String subject,
}) async {
  final plan = planDelete(table: table, id: id, subject: subject);
  final int affected;
  try {
    affected = await database.execute(plan.sql, plan.parameters);
  } on DatabaseForeignKeyViolationException {
    return const CrudHttpResult(409, {'error': 'row is still referenced'});
  }
  final owner = ownerColumn(table);
  if (owner != null && affected == 0) {
    final state = await _rowState(database, table, id);
    if (state.exists) {
      throw const OwnershipException('row is owned by someone else');
    }
  }
  return CrudHttpResult(200, {'applied': affected});
}

Future<({bool exists, String? owner})> _rowState(
  CrudSql database,
  String table,
  String id,
) async {
  final column = ownerColumn(table);
  final selected = column ?? 'id';
  final rows = await database.query(
    'SELECT $selected FROM $table WHERE id = @id',
    {'id': id},
  );
  if (rows.isEmpty) return (exists: false, owner: null);
  return (
    exists: true,
    owner: column == null ? null : rows.first.first as String?,
  );
}

Map<String, Object?> _values(String rawBody) {
  if (rawBody.isEmpty) return {};
  final decoded = jsonDecode(rawBody);
  if (decoded is! Map) throw const FormatException('json object required');
  return {
    for (final entry in decoded.entries)
      if (entry.key != 'id') '${entry.key}': entry.value,
  };
}

String _bearer(String? header) {
  if (header == null || !header.startsWith('Bearer ')) {
    throw const JwtException('missing token');
  }
  return header.substring('Bearer '.length);
}

Iterable<String> _statements(String script) sync* {
  final buffer = StringBuffer();
  for (final line in script.split('\n')) {
    if (line.trim().startsWith('--')) continue;
    buffer.writeln(line);
  }
  for (final part in buffer.toString().split(';')) {
    final statement = part.trim();
    if (statement.isNotEmpty) yield statement;
  }
}
