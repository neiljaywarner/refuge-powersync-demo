import 'dart:convert';

import 'package:refuge_ps_server/src/auth/powersync_jwt.dart';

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

const _ownerColumn = {
  'sanctuary_reflections': 'author_id',
  'sanctuary_comments': 'author_id',
  'direct_messages': 'sender_id',
};

class CrudPlan {
  const CrudPlan(this.sql, this.parameters);

  final String sql;
  final Map<String, Object?> parameters;
}

class CrudHttpResult {
  const CrudHttpResult(this.status, this.body);

  final int status;
  final Map<String, Object?> body;
}

class OwnershipException implements Exception {
  const OwnershipException(this.message);
  final String message;
}

/// Idempotent upsert SQL. The table name must be on the allowlist.
CrudPlan planUpsert({
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) {
  final columns = _columns[table];
  if (columns == null) throw ArgumentError('unknown table');
  final owner = _ownerColumn[table];
  if (owner != null && values[owner] != subject) {
    throw OwnershipException('$owner must match the caller');
  }
  final parameters = <String, Object?>{'id': id, 'subject': subject};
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

class MemoryCrudStore {
  final Map<String, Map<String, Map<String, Object?>>> _tables = {};

  int rowCount(String table) => _tables[table]?.length ?? 0;

  List<Map<String, Object?>> rows(String table) =>
      _tables[table]?.values.toList() ?? [];

  Map<String, Object?>? row(String table, String id) => _tables[table]?[id];

  void save(String table, String id, Map<String, Object?> values) {
    _tables.putIfAbsent(table, () => {})[id] = {...values, 'id': id};
  }

  bool remove(String table, String id) => _tables[table]?.remove(id) != null;
}

CrudHttpResult handleCrud({
  required String method,
  required String path,
  required String? authorization,
  required String rawBody,
  required MemoryCrudStore store,
  required String jwtKeyB64Url,
  DateTime? now,
}) {
  final match = RegExp(r'^/api/crud/([a-z_]+)/([^/]+)$').firstMatch(path);
  if (match == null || (method != 'PUT' && method != 'DELETE')) {
    return const CrudHttpResult(404, {'error': 'not found'});
  }
  final PowerSyncClaims claims;
  try {
    claims = verifyPowerSyncJwt(
      token: _bearer(authorization),
      keyB64Url: jwtKeyB64Url,
      now: now,
    );
  } on JwtException catch (error) {
    return CrudHttpResult(401, {'error': error.message});
  }
  final table = match.group(1)!;
  final id = Uri.decodeComponent(match.group(2)!);
  try {
    if (method == 'DELETE') {
      return _delete(store, table: table, id: id, subject: claims.subject);
    }
    return _put(
      store,
      table: table,
      id: id,
      subject: claims.subject,
      rawBody: rawBody,
    );
  } on OwnershipException catch (error) {
    return CrudHttpResult(403, {'error': error.message});
  } on ArgumentError {
    return const CrudHttpResult(400, {'error': 'unknown table'});
  }
}

CrudHttpResult _put(
  MemoryCrudStore store, {
  required String table,
  required String id,
  required String subject,
  required String rawBody,
}) {
  final decoded = rawBody.isEmpty ? <String, Object?>{} : jsonDecode(rawBody);
  if (decoded is! Map) {
    return const CrudHttpResult(400, {'error': 'json object required'});
  }
  final values = <String, Object?>{
    for (final entry in decoded.entries)
      if (entry.key != 'id') entry.key.toString(): entry.value,
  };
  final owner = _ownerColumn[table];
  final existing = store.row(table, id);
  if (owner != null && existing != null && existing[owner] != subject) {
    throw const OwnershipException('row is owned by someone else');
  }
  planUpsert(table: table, id: id, subject: subject, values: values);
  store.save(table, id, values);
  return const CrudHttpResult(200, {'applied': 1});
}

CrudHttpResult _delete(
  MemoryCrudStore store, {
  required String table,
  required String id,
  required String subject,
}) {
  if (!_columns.containsKey(table)) throw ArgumentError('unknown table');
  final owner = _ownerColumn[table];
  final existing = store.row(table, id);
  if (owner != null && existing != null && existing[owner] != subject) {
    throw const OwnershipException('row is owned by someone else');
  }
  final removed = store.remove(table, id);
  return CrudHttpResult(200, {'applied': removed ? 1 : 0});
}

String _bearer(String? header) {
  if (header == null || !header.startsWith('Bearer ')) {
    throw const JwtException('missing token');
  }
  return header.substring('Bearer '.length);
}
