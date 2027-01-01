import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:serverpod/serverpod.dart';

import '../auth/demo_token.dart';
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
  'feature_votes': ['id', 'votes', 'voter_ids', 'updated_at'],
  'belong_saved_posts': ['id', 'user_id', 'post_id', 'data', 'saved_at'],
  'auxano_lesson_progress': ['id', 'lesson_id', 'completed', 'completed_at'],
  'auxano_lesson_reflections': ['id', 'lesson_id', 'body', 'updated_at'],
  'belong_posts': ['id', 'author_id', 'space_key', 'data', 'created_at'],
  'belong_comments': [
    'id',
    'author_id',
    'post_id',
    'parent_comment_id',
    'data',
    'created_at',
  ],
  'belong_care_reactions': ['id', 'user_id', 'post_id', 'reaction_type', 'created_at'],
};

const _required = {
  'sanctuary_spaces': ['slug', 'title', 'description', 'sort_order'],
  'sanctuary_reflections': ['space_id', 'author_id', 'author_name', 'body'],
  'sanctuary_comments': ['reflection_id', 'author_id', 'author_name', 'body'],
  'direct_messages': ['sender_id', 'recipient_id', 'sender_name', 'body'],
  'feature_votes': ['votes', 'voter_ids', 'updated_at'],
  'belong_saved_posts': ['user_id', 'post_id', 'data', 'saved_at'],
  'auxano_lesson_progress': ['lesson_id', 'completed'],
  'auxano_lesson_reflections': ['lesson_id', 'body', 'updated_at'],
  'belong_posts': ['author_id', 'space_key', 'data', 'created_at'],
  'belong_comments': ['author_id', 'post_id', 'data', 'created_at'],
  'belong_care_reactions': ['user_id', 'post_id', 'reaction_type', 'created_at'],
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

  /// Runs [action] on one transaction-scoped executor. A throw rolls it back.
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action);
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

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => _session.db.transaction(
    (transaction) => action(_SessionTx(_session, transaction)),
  );
}

/// Statements bound to one Serverpod transaction.
final class _SessionTx implements CrudSql {
  _SessionTx(this._session, this._transaction);

  final Session _session;
  final Transaction _transaction;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) => _session.db.unsafeExecute(
    sql,
    parameters: _parameters(parameters),
    transaction: _transaction,
  );

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final result = await _session.db.unsafeQuery(
      sql,
      parameters: _parameters(parameters),
      transaction: _transaction,
    );
    return [for (final row in result) row.toList()];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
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
    required this.sslMode,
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

  /// TLS mode for the publication connection.
  final pg.SslMode sslMode;

  @override
  String toString() => 'CrudDatabaseTarget($host:$port/$database as $username)';
}

/// The same database the gateway and `PS_DATA_SOURCE_URI` use.
///
/// Host, port, and password follow `DATABASE_HOST`, `DATABASE_PORT`, and
/// `DATABASE_PASSWORD`. The database name stays `refuge_powersync`.
///
/// An empty password is `demo-only` only when the host is local and
/// `CRUD_ALLOW_DEMO_PASSWORD` is `true`. A remote host still needs
/// `DATABASE_PASSWORD`. `DATABASE_SSLMODE` is `disable`, `require`, or
/// `verifyFull`. When it is unset, local hosts use `disable` and every other
/// host uses
/// `verifyFull`. `require` stays available for a deployment that must skip
/// certificate checks.
CrudDatabaseTarget crudDatabaseTarget(Map<String, String> environment) {
  final rawPort = environment['DATABASE_PORT'];
  final host = _text(environment['DATABASE_HOST'], '127.0.0.1');
  return CrudDatabaseTarget(
    host: host,
    port: rawPort == null || rawPort.isEmpty ? 5432 : int.parse(rawPort),
    database: 'refuge_powersync',
    username: 'refuge_app',
    password: _databasePassword(environment, host),
    sslMode: _sslMode(environment, host),
  );
}

String _databasePassword(Map<String, String> environment, String host) {
  final password = environment['DATABASE_PASSWORD'];
  if (password != null && password.isNotEmpty) return password;
  if (environment['CRUD_ALLOW_DEMO_PASSWORD'] == 'true' && _localHost(host)) {
    return 'demo-only';
  }
  throw StateError('DATABASE_PASSWORD is required');
}

pg.SslMode _sslMode(Map<String, String> environment, String host) {
  final configured = environment['DATABASE_SSLMODE'];
  if (configured == null || configured.isEmpty) {
    return _localHost(host) ? .disable : .verifyFull;
  }
  return switch (configured) {
    'disable' => .disable,
    'require' => .require,
    'verifyFull' => .verifyFull,
    _ => throw ArgumentError.value(
      configured,
      'DATABASE_SSLMODE',
      'must be disable, require, or verifyFull',
    ),
  };
}

bool _localHost(String host) => host == 'localhost' || host == '127.0.0.1' || host == '::1';

String _text(String? value, String fallback) => value == null || value.isEmpty ? fallback : value;

final _publicationPools = <String, PostgresCrudSql>{};

/// Closes all cached publication database pools.
Future<void> closeCrudDatabases() async {
  final pools = _publicationPools.values.toList();
  _publicationPools.clear();
  for (final pool in pools) {
    await pool.close();
  }
}

/// Opens one pool per distinct [target] and reuses it for later calls.
///
/// Host, port, database, user, password, and TLS mode are all part of the
/// key. A second call with the same target returns the same pool.
Future<CrudSql> connectCrudDatabase(CrudDatabaseTarget target) async {
  final key = _poolKey(target);
  final existing = _publicationPools[key];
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
      sslMode: target.sslMode,
    ),
  );
  final sql = PostgresCrudSql(pool);
  _publicationPools[key] = sql;
  return sql;
}

String _poolKey(CrudDatabaseTarget target) =>
    '${target.host}\u0000${target.port}\u0000${target.database}\u0000'
    '${target.username}\u0000${target.password}\u0000${target.sslMode.name}';

/// [CrudSql] for the PowerSync publication database.
final class PostgresCrudSql implements CrudSql {
  /// Creates an executor for [pool].
  PostgresCrudSql(this._pool);

  final pg.Pool<void> _pool;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    final result = await _run(_pool, sql, parameters);
    return result.affectedRows;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final result = await _run(_pool, sql, parameters);
    return [for (final row in result) row.toList()];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) =>
      _pool.runTx((session) => action(_PostgresTx(session)));

  /// Closes the underlying connection pool.
  Future<void> close() => _pool.close();
}

/// Statements bound to one pooled transaction.
final class _PostgresTx implements CrudSql {
  _PostgresTx(this._session);

  final pg.Session _session;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    final result = await _run(_session, sql, parameters);
    return result.affectedRows;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    final result = await _run(_session, sql, parameters);
    return [for (final row in result) row.toList()];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

Future<pg.Result> _run(
  pg.Session executor,
  String sql,
  Map<String, Object?> parameters,
) async {
  try {
    return await executor.execute(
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
    if (error.code == '23505') {
      throw DatabaseUniqueViolationException(
        error.message,
        code: error.code,
        detail: error.detail,
        tableName: error.tableName,
        columnName: error.columnName,
        constraintName: error.constraintName,
      );
    }
    if (error.code == '23502' || _invalidColumnValue(error.code)) {
      throw DatabaseQueryException(
        error.message,
        code: error.code,
        detail: error.detail,
        tableName: error.tableName,
        columnName: error.columnName,
        constraintName: error.constraintName,
      );
    }
    rethrow;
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
  'sanctuary_spaces' || 'feature_votes' => null,
  'auxano_lesson_progress' || 'auxano_lesson_reflections' => null,
  'belong_saved_posts' => 'user_id',
  'belong_posts' || 'belong_comments' => 'author_id',
  'belong_care_reactions' => 'user_id',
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
  final relation = _public(table);
  final ownerGuard = owner == null ? '' : ' WHERE $relation.$owner = @subject';
  final sql =
      '''
INSERT INTO $relation (id, ${names.join(', ')})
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
  final relation = _public(table);
  final ownerGuard = owner == null ? '' : ' AND $relation.$owner = @subject';
  return CrudPlan(
    'UPDATE $relation SET ${sets.join(', ')} WHERE id = @id$ownerGuard',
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
  final relation = _public(table);
  final parameters = <String, Object?>{'id': id};
  if (owner == null) {
    return CrudPlan('DELETE FROM $relation WHERE id = @id', parameters);
  }
  parameters['subject'] = subject;
  return CrudPlan(
    'DELETE FROM $relation WHERE id = @id AND $owner = @subject',
    parameters,
  );
}

String _public(String table) => 'public.$table';

/// Additive sanctuary DDL compiled into the server. CRUD does not read `sql/`
/// from the working directory or the runtime image.
const _sanctuaryCrudSql = r'''
-- Additive sanctuary tables for the Serverpod CRUD upload.
-- Safe to run more than once. Run this as a role that owns the tables and,
-- when the powersync publication exists, owns that publication too.
-- ALTER PUBLICATION ADD TABLE requires both. refuge_app cannot run this.
-- Create NOLOGIN role refuge_admin first when refuge_app or powersync_role
-- owns schema public or crud_upload_receipts. That role owns the schema and
-- the receipts table. The replication role does not.
-- POST /batch only checks these tables. A fresh database can use
-- infra/postgres/01-init.sql instead. This script grants refuge_app the same
-- row access as that initializer, keeps receipts append-only, and, when the
-- powersync publication is already present, adds any public sanctuary table
-- that is not a member. Receipts stay out of the publication. A FOR ALL
-- TABLES publication, a schema publication, and an existing receipt member
-- are refused before receipts are created, because any of those would
-- publish them.

CREATE TABLE IF NOT EXISTS public.sanctuary_spaces (
  id TEXT PRIMARY KEY,
  slug TEXT NOT NULL UNIQUE,
  title TEXT NOT NULL,
  description TEXT NOT NULL,
  sort_order INTEGER NOT NULL DEFAULT 0,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.sanctuary_reflections (
  id TEXT PRIMARY KEY,
  space_id TEXT NOT NULL REFERENCES public.sanctuary_spaces (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.sanctuary_comments (
  id TEXT PRIMARY KEY,
  reflection_id TEXT NOT NULL REFERENCES public.sanctuary_reflections (id),
  parent_comment_id TEXT REFERENCES public.sanctuary_comments (id),
  author_id TEXT NOT NULL,
  author_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.direct_messages (
  id TEXT PRIMARY KEY,
  sender_id TEXT NOT NULL,
  recipient_id TEXT NOT NULL,
  sender_name TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

CREATE TABLE IF NOT EXISTS public.belong_care_reactions (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL,
  post_id TEXT NOT NULL,
  reaction_type TEXT NOT NULL,
  created_at TEXT NOT NULL
);

-- Completed POST /batch results. A retry returns the stored count and does
-- not run those operations again. Stop before creating the table when the
-- publication would publish every new table.
DO $$
BEGIN
  IF EXISTS (
    SELECT 1 FROM pg_publication
    WHERE pubname = 'powersync' AND puballtables
  ) THEN
    RAISE EXCEPTION
      'powersync is FOR ALL TABLES and would publish crud_upload_receipts';
  END IF;
  IF EXISTS (
    SELECT 1
    FROM pg_publication_namespace
    JOIN pg_publication
      ON pg_publication.oid = pg_publication_namespace.pnpubid
    JOIN pg_namespace
      ON pg_namespace.oid = pg_publication_namespace.pnnspid
    WHERE pg_publication.pubname = 'powersync'
      AND pg_namespace.nspname = 'public'
  ) THEN
    RAISE EXCEPTION
      'powersync publishes schema public and would publish crud_upload_receipts';
  END IF;
  IF to_regclass('public.crud_upload_receipts') IS NOT NULL AND EXISTS (
    SELECT 1
    FROM pg_publication_rel
    JOIN pg_publication
      ON pg_publication.oid = pg_publication_rel.prpubid
    WHERE pg_publication.pubname = 'powersync'
      AND pg_publication_rel.prrelid = to_regclass('public.crud_upload_receipts')
  ) THEN
    RAISE EXCEPTION
      'powersync already publishes crud_upload_receipts';
  END IF;
END
$$;

CREATE TABLE IF NOT EXISTS public.crud_upload_receipts (
  id TEXT PRIMARY KEY,
  subject TEXT NOT NULL,
  applied INTEGER NOT NULL
);

-- refuge_app can change sanctuary rows. Receipts stay append-only: no
-- UPDATE, DELETE, or TRUNCATE, so a retry cannot erase a completed upload.
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sanctuary_spaces TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sanctuary_reflections TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.sanctuary_comments TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.direct_messages TO refuge_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.belong_care_reactions TO refuge_app;
GRANT SELECT, INSERT ON public.crud_upload_receipts TO refuge_app;
REVOKE UPDATE, DELETE, TRUNCATE ON public.crud_upload_receipts FROM refuge_app;

-- Replication grants and publication membership apply only when that role or
-- publication already exists, so a scratch database can still create tables.
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'refuge_admin') THEN
    ALTER TABLE public.crud_upload_receipts OWNER TO refuge_admin;
    IF EXISTS (
      SELECT 1
      FROM pg_namespace
      JOIN pg_roles ON pg_roles.oid = pg_namespace.nspowner
      WHERE pg_namespace.nspname = 'public'
        AND pg_roles.rolname IN ('refuge_app', 'powersync_role')
    ) THEN
      ALTER SCHEMA public OWNER TO refuge_admin;
    END IF;
  ELSIF EXISTS (
    SELECT 1
    FROM pg_class
    JOIN pg_namespace ON pg_namespace.oid = pg_class.relnamespace
    JOIN pg_roles ON pg_roles.oid = pg_class.relowner
    WHERE pg_namespace.nspname = 'public'
      AND pg_class.relname = 'crud_upload_receipts'
      AND pg_roles.rolname IN ('refuge_app', 'powersync_role')
  ) OR EXISTS (
    SELECT 1
    FROM pg_namespace
    JOIN pg_roles ON pg_roles.oid = pg_namespace.nspowner
    WHERE pg_namespace.nspname = 'public'
      AND pg_roles.rolname IN ('refuge_app', 'powersync_role')
  ) THEN
    RAISE EXCEPTION
      'create NOLOGIN role refuge_admin before this script';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'powersync_role') THEN
    GRANT SELECT ON public.sanctuary_spaces TO powersync_role;
    GRANT SELECT ON public.sanctuary_reflections TO powersync_role;
    GRANT SELECT ON public.sanctuary_comments TO powersync_role;
    GRANT SELECT ON public.direct_messages TO powersync_role;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_publication WHERE pubname = 'powersync') THEN
    RETURN;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.sanctuary_spaces'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.sanctuary_spaces;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.sanctuary_reflections'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.sanctuary_reflections;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.sanctuary_comments'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.sanctuary_comments;
  END IF;
  IF NOT EXISTS (
    SELECT 1 FROM pg_publication_rel
    WHERE prpubid = (SELECT oid FROM pg_publication WHERE pubname = 'powersync')
      AND prrelid = 'public.direct_messages'::regclass
  ) THEN
    ALTER PUBLICATION powersync ADD TABLE public.direct_messages;
  END IF;
END
$$;

INSERT INTO public.sanctuary_spaces (id, slug, title, description, sort_order)
VALUES
  ('space-notes', 'notes', 'Notes', 'A shared reading table', 0),
  ('space-prayer', 'prayer', 'Prayer', 'Requests and thanks', 1),
  ('space-study', 'study', 'Study', 'Passages and questions', 2)
ON CONFLICT (id) DO NOTHING;
''';

/// Returns the additive sanctuary schema. The checked-in `sql/` script matches
/// this string; the running server does not open that file.
String loadSanctuarySchema() => _sanctuaryCrudSql;

const _sanctuaryTables = [
  'sanctuary_spaces',
  'sanctuary_reflections',
  'sanctuary_comments',
  'direct_messages',
  'crud_upload_receipts',
];

final _schemaReady = Expando<Future<void>>();

/// Checks that the sanctuary tables and the receipt table are readable.
///
/// [POST /batch] calls this and does not create tables. An empty database is
/// prepared with [bootstrapSanctuaryTables] or `sql/sanctuary_crud.sql`. A
/// failed check is forgotten so the next request can try again after a
/// migration. Concurrent callers share that one attempt.
Future<void> verifySanctuaryTables(CrudSql database) {
  final existing = _schemaReady[database];
  if (existing != null) return existing;
  final ready = _probeSanctuaryTables(database);
  _schemaReady[database] = ready;
  return ready.catchError((Object error, StackTrace stack) {
    if (identical(_schemaReady[database], ready)) {
      _schemaReady[database] = null;
    }
    Error.throwWithStackTrace(error, stack);
  });
}

Future<void> _probeSanctuaryTables(CrudSql database) async {
  for (final table in _sanctuaryTables) {
    try {
      await database.query('SELECT 1 FROM ${_public(table)} LIMIT 0', const {});
    } on DatabaseQueryException catch (error) {
      if (!_schemaUnavailable(error.code)) rethrow;
      throw StateError(_schemaMessage(table));
    } on pg.ServerException catch (error) {
      if (!_schemaUnavailable(error.code)) rethrow;
      throw StateError(_schemaMessage(table));
    }
  }
}

bool _schemaUnavailable(String? code) => code == '42P01' || code == '42501';

String _schemaMessage(String table) =>
    '$table is not provisioned. Run sql/sanctuary_crud.sql before POST /batch.';

final _bootstrapped = Expando<Future<void>>();

/// Creates the sanctuary tables and grants receipt read and insert.
///
/// This is the empty-database path. [POST /batch] does not call it. A failed
/// attempt is forgotten so the next call can try again. Concurrent callers
/// share that one attempt.
Future<void> bootstrapSanctuaryTables(CrudSql database) {
  final existing = _bootstrapped[database];
  if (existing != null) return existing;
  final ready = _bootstrapSanctuaryTables(database);
  _bootstrapped[database] = ready;
  return ready.catchError((Object error, StackTrace stack) {
    if (identical(_bootstrapped[database], ready)) {
      _bootstrapped[database] = null;
    }
    Error.throwWithStackTrace(error, stack);
  });
}

Future<void> _bootstrapSanctuaryTables(CrudSql database) async {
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

/// How long [readCrudBody] waits for the whole body.
///
/// Relic's native listener defaults `bodyTimeout` to 30 seconds and answers
/// 408 for an inline body that stalls (`relic_native.zig`). Serverpod 4.2.0
/// binds that listener without replacing the default. A chunked body is
/// streamed to this handler, and the IO adapter fallback has no body
/// deadline, so the read keeps the legacy gateway's ten-second limit and
/// cancels the stream itself.
const crudBodyTimeout = Duration(seconds: 10);

/// Thrown when [readCrudBody] is still waiting after [crudBodyTimeout].
final class BodyTimeoutException implements Exception {
  /// Creates the timeout.
  const BodyTimeoutException();
}

/// Collects [chunks] until [crudMaxBodyBytes] or [timeout]. The chunk that
/// crosses the limit is not kept, and later chunks are not pulled. A stall
/// cancels [chunks].
Future<String> readCrudBody(
  Stream<List<int>> chunks, {
  Duration timeout = crudBodyTimeout,
}) async {
  final builder = BytesBuilder(copy: false);
  final iterator = StreamIterator(chunks);
  final watch = Stopwatch()..start();
  Object? failure;
  try {
    while (true) {
      final left = timeout - watch.elapsed;
      if (left <= Duration.zero) throw const BodyTimeoutException();
      final more = await iterator.moveNext().timeout(
        left,
        onTimeout: () => throw const BodyTimeoutException(),
      );
      if (!more) break;
      final chunk = iterator.current;
      if (builder.length + chunk.length > crudMaxBodyBytes) {
        throw const PayloadTooLargeException();
      }
      builder.add(chunk);
    }
  } catch (error) {
    failure = error;
    unawaited(iterator.cancel());
    rethrow;
  } finally {
    if (failure == null) await iterator.cancel();
  }
  return utf8.decode(builder.takeBytes());
}

/// Largest number of operations in one `POST /batch` body.
const crudBatchLimit = 50;

/// One operation inside a `{"crud": [...]}` batch.
final class CrudBatchOp {
  /// Creates an operation.
  const CrudBatchOp({
    required this.op,
    required this.table,
    required this.id,
    required this.data,
  });

  /// `PUT`, `PATCH`, or `DELETE`.
  final String op;

  /// Allowlisted table.
  final String table;

  /// Row id.
  final String id;

  /// Column values. Null for `DELETE`.
  final Map<String, Object?>? data;
}

/// Checks the bearer token before [readBody], then applies `POST /batch`.
///
/// An oversized body is 413 and runs no SQL. Invalid UTF-8 is 400. When
/// [clock] is set, expiry is checked again after the body arrives.
Future<CrudHttpResult> receiveBatch({
  required CrudSql database,
  required String? authorization,
  required Future<String> Function() readBody,
  required String jwtKeyB64Url,
  PowerSyncBearerVerifier verifier = const Hs256PowerSyncBearer(),
  DateTime? now,
  DateTime Function()? clock,
  bool demoWritesEnabled = false,
}) async {
  DateTime? current() => clock?.call() ?? now;
  try {
    verifier.verify(
      token: _bearer(authorization),
      keyB64Url: jwtKeyB64Url,
      now: current(),
    );
  } on JwtException catch (error) {
    return CrudHttpResult(401, {'error': error.message});
  }
  final String rawBody;
  try {
    rawBody = await readBody();
  } on PayloadTooLargeException {
    return const CrudHttpResult(413, {'error': 'payload too large'});
  } on BodyTimeoutException {
    return const CrudHttpResult(408, {'error': 'request body timeout'});
  } on MaxBodySizeExceeded {
    return const CrudHttpResult(413, {'error': 'payload too large'});
  } on FormatException catch (error) {
    return CrudHttpResult(400, {'error': error.message});
  }
  return applyBatch(
    database: database,
    authorization: authorization,
    rawBody: rawBody,
    jwtKeyB64Url: jwtKeyB64Url,
    verifier: verifier,
    now: current(),
    demoWritesEnabled: demoWritesEnabled,
  );
}

/// Applies every op in a `{"crud": [...]}` body, or rolls them all back.
///
/// An `uploadId` names this attempt. A retry sends the same id and receives
/// the stored applied count. The receipt is claimed with a transaction lock
/// before the operations run, so a retry that overlaps the original waits
/// and then returns that count. It does not write, and a newer row stays.
/// A later submission sends a new id and runs again.
///
/// The id is namespaced by the authenticated user. These tables have no
/// tenant id. A PowerSync transaction id is a counter in one local database.
/// It repeats on another device and after a reset, so the connector must
/// include that database's identity or store its own id with the queued work.
///
/// When `uploadId` is omitted, the id is a hash of the caller and the
/// canonical operation list. That retry is safe, and it also treats a later
/// identical body as the same upload, so an intervening edit is not
/// overwritten and is not restored either. Send a new `uploadId` to apply
/// the same operations after the data changes.
Future<CrudHttpResult> applyBatch({
  required CrudSql database,
  required String? authorization,
  required String rawBody,
  required String jwtKeyB64Url,
  PowerSyncBearerVerifier verifier = const Hs256PowerSyncBearer(),
  DateTime? now,
  bool demoWritesEnabled = false,
}) async {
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
  final String? uploadId;
  final List<CrudBatchOp> operations;
  try {
    final decoded = jsonDecode(rawBody);
    _rejectNonFinite(decoded);
    uploadId = _uploadIdOf(decoded);
    operations = parseCrudBatch(rawBody);
  } on FormatException catch (error) {
    return CrudHttpResult(400, {'error': error.message});
  } on ArgumentError catch (error) {
    return CrudHttpResult(400, {'error': '${error.message}'});
  }
  // Pre-prod demo writes (neiljaywarner/refuge#1329). Every demo visitor shares
  // [preProdDemoUserId], and the client pins that id, so demo writes are scoped
  // to rows the demo member owns and to the Belong feed tables only. While
  // [demoWritesEnabled] is false (ALLOW_PREPROD_DEMO off) the demo member stays
  // read-only, as before. 403 is a conclusive reject for the client, which
  // drops the queued write instead of retrying it.
  final demo = claims.subject == preProdDemoUserId;
  if (demo) {
    final refusal = demoWriteRefusal(operations, enabled: demoWritesEnabled);
    if (refusal != null) return refusal;
  }
  final receiptId = _uploadReceiptId(claims.subject, operations, uploadId);
  try {
    await verifySanctuaryTables(database);
    await _ensureCareReactionsTable(database);
    if (demo) await purgeExpiredDemoRows(database, now: now ?? DateTime.now());
    final applied = await _applyClaimed(
      database,
      receiptId: receiptId,
      subject: claims.subject,
      operations: operations,
    );
    return CrudHttpResult(200, {'applied': applied});
  } on _BatchRejected catch (rejected) {
    return rejected.result;
  } on DatabaseUniqueViolationException {
    final saved = await _savedUpload(database, receiptId, claims.subject);
    if (saved != null) return CrudHttpResult(200, {'applied': saved});
    rethrow;
  } on OwnershipException catch (error) {
    return CrudHttpResult(403, {'error': error.message});
  } on FormatException catch (error) {
    return CrudHttpResult(400, {'error': error.message});
  } on ArgumentError catch (error) {
    return CrudHttpResult(400, {'error': '${error.message}'});
  }
}

void _rejectNonFinite(Object? value) {
  if (value is double && !value.isFinite) {
    throw const FormatException('json number must be finite');
  }
  if (value is Map) {
    for (final nested in value.values) {
      _rejectNonFinite(nested);
    }
  } else if (value is List) {
    for (final nested in value) {
      _rejectNonFinite(nested);
    }
  }
}

/// Reads `uploadId` when the body carries one.
String? _uploadIdOf(Object? decoded) {
  if (decoded is! Map || !decoded.containsKey('uploadId')) return null;
  final value = decoded['uploadId'];
  if (value is! String || value.isEmpty || value.length > 128) {
    throw ArgumentError('uploadId must be 1 to 128 characters');
  }
  return value;
}

/// Reads a PowerSync `crud` batch. The list holds 1 to [crudBatchLimit] ops.
List<CrudBatchOp> parseCrudBatch(String rawBody) {
  if (rawBody.isEmpty) throw const FormatException('json object required');
  final decoded = jsonDecode(rawBody);
  if (decoded is! Map) throw const FormatException('json object required');
  final crud = decoded['crud'];
  if (crud is! List || crud.isEmpty || crud.length > crudBatchLimit) {
    throw ArgumentError('crud must contain 1 to $crudBatchLimit operations');
  }
  return [for (final item in crud) _batchOp(item)];
}

const _writes = {'PUT', 'PATCH', 'DELETE'};

CrudBatchOp _batchOp(Object? raw) {
  if (raw is! Map) throw const FormatException('crud item must be an object');
  final op = raw['op']?.toString().trim().toUpperCase();
  if (op is! String || !_writes.contains(op)) {
    throw ArgumentError('unsupported crud op');
  }
  final table = raw['table']?.toString() ?? '';
  if (!_columns.containsKey(table)) throw ArgumentError('unknown table');
  final id = raw['id']?.toString() ?? '';
  if (id.isEmpty) throw ArgumentError('row id must not be empty');
  if (op == 'DELETE') {
    return CrudBatchOp(op: op, table: table, id: id, data: null);
  }
  final data = raw['opData'];
  if (data is! Map) throw const FormatException('opData must be an object');
  return CrudBatchOp(
    op: op,
    table: table,
    id: id,
    data: {
      for (final entry in data.entries)
        if (entry.key != 'id') '${entry.key}': entry.value,
    },
  );
}

Future<CrudHttpResult> _applyOp(
  CrudSql database,
  CrudBatchOp operation,
  String subject,
) {
  final data = operation.data;
  if (data == null) {
    if (subject == preProdDemoUserId && operation.table == 'feature_votes') {
      return Future.value(
        const CrudHttpResult(403, {'error': 'demo session cannot delete a shared vote tally'}),
      );
    }
    return _delete(
      database,
      table: operation.table,
      id: operation.id,
      subject: subject,
    );
  }
  if (subject == preProdDemoUserId && operation.table == 'feature_votes') {
    return _mergeDemoVote(database, operation, subject);
  }
  return _write(
    database,
    method: operation.op,
    table: operation.table,
    id: operation.id,
    subject: subject,
    values: data,
  );
}

/// Stops a batch after a permanent client error so the transaction rolls back.
final class _BatchRejected implements Exception {
  const _BatchRejected(this.result);

  final CrudHttpResult result;
}

Future<CrudHttpResult> _write(
  CrudSql database, {
  required String method,
  required String table,
  required String id,
  required String subject,
  required Map<String, Object?> values,
}) async {
  final owner = ownerColumn(table);
  if (owner != null && values.containsKey(owner) && values[owner] != subject) {
    throw OwnershipException('$owner must match the caller');
  }
  final full = isFullRow(table, values);
  final locked = await _lockedRow(
    database,
    table,
    id,
    values,
    fullPut: method == 'PUT' && full,
  );
  if (owner != null && locked.exists && locked.owner != subject) {
    throw const OwnershipException('row is owned by someone else');
  }
  if (method == 'PUT' && !full && !locked.exists) {
    throw ArgumentError('missing required fields for insert');
  }
  if (locked.matches) {
    return const CrudHttpResult(200, {'applied': 1});
  }
  if (await _slugOwnedByOtherId(database, table, id, values)) {
    return const CrudHttpResult(409, {
      'error': 'row conflicts with an existing value',
    });
  }
  final upsert = method == 'PUT' && full;
  final plan = upsert
      ? planUpsert(table: table, id: id, subject: subject, values: values)
      : planPatch(table: table, id: id, subject: subject, values: values);
  final int affected;
  try {
    affected = await _executeWrite(database, plan.sql, plan.parameters);
  } on DatabaseForeignKeyViolationException {
    return const CrudHttpResult(409, {'error': 'referenced row is missing'});
  } on DatabaseUniqueViolationException catch (error) {
    if (_conflictTargetsThisId(error, id)) {
      return const CrudHttpResult(200, {'applied': 1});
    }
    return const CrudHttpResult(409, {
      'error': 'row conflicts with an existing value',
    });
  } on DatabaseQueryException catch (error) {
    if (error.code == '23502') {
      return const CrudHttpResult(409, {'error': 'required column is null'});
    }
    if (!_invalidColumnValue(error.code)) rethrow;
    return const CrudHttpResult(409, {'error': 'invalid column value'});
  }
  if (upsert && owner != null && affected == 0) {
    throw const OwnershipException('row is owned by someone else');
  }
  return CrudHttpResult(200, {'applied': affected == 0 ? 0 : 1});
}

bool _conflictTargetsThisId(DatabaseQueryException error, String id) {
  final detail = error.detail;
  const prefix = 'Key (id)=(';
  const suffix = ') already exists.';
  if (detail == null || !detail.startsWith(prefix) || !detail.endsWith(suffix)) {
    return false;
  }
  return detail.substring(prefix.length, detail.length - suffix.length) == id;
}

Future<bool> _slugOwnedByOtherId(
  CrudSql database,
  String table,
  String id,
  Map<String, Object?> values,
) async {
  if (table != 'sanctuary_spaces' || !values.containsKey('slug')) return false;
  final rows = await database.query(
    'SELECT id FROM public.sanctuary_spaces WHERE slug = @slug',
    {'slug': values['slug']},
  );
  return rows.any((row) => row.first != id);
}

/// Runs one write. The publication adapter aborts the transaction on error,
/// so that path rolls back to a savepoint first. Serverpod already does that
/// around each statement.
Future<int> _executeWrite(
  CrudSql database,
  String sql,
  Map<String, Object?> parameters,
) async {
  if (database is _SessionTx) return database.execute(sql, parameters);
  await database.execute('SAVEPOINT crud_write', const {});
  try {
    final affected = await database.execute(sql, parameters);
    await database.execute('RELEASE SAVEPOINT crud_write', const {});
    return affected;
  } catch (error) {
    await database.execute('ROLLBACK TO SAVEPOINT crud_write', const {});
    rethrow;
  }
}

/// Owner and compared values from one `FOR UPDATE` read.
final class _LockedRow {
  const _LockedRow({
    required this.exists,
    required this.owner,
    required this.matches,
  });

  final bool exists;
  final String? owner;
  final bool matches;
}

Future<_LockedRow> _lockedRow(
  CrudSql database,
  String table,
  String id,
  Map<String, Object?> values, {
  required bool fullPut,
}) async {
  final owner = ownerColumn(table);
  final compared = [
    for (final column in _columns[table]!)
      if (column != 'id' && column != owner && (fullPut || values.containsKey(column))) column,
  ];
  final selected = [?owner, ...compared];
  if (selected.isEmpty) {
    return const _LockedRow(exists: false, owner: null, matches: false);
  }
  final rows = await database.query(
    'SELECT ${selected.join(', ')} FROM ${_public(table)} '
    'WHERE id = @id FOR UPDATE',
    {'id': id},
  );
  if (rows.length != 1) {
    return const _LockedRow(exists: false, owner: null, matches: false);
  }
  final stored = rows.single;
  var index = 0;
  String? storedOwner;
  if (owner != null) {
    storedOwner = stored[index] as String?;
    index += 1;
  }
  var matches = compared.isNotEmpty;
  for (final column in compared) {
    if (stored[index] != values[column]) matches = false;
    index += 1;
  }
  return _LockedRow(exists: true, owner: storedOwner, matches: matches);
}

const _uploadAttempts = 3;

Future<int> _applyClaimed(
  CrudSql database, {
  required String receiptId,
  required String subject,
  required List<CrudBatchOp> operations,
}) async {
  for (var attempt = 1; ; attempt++) {
    try {
      return await database.transaction((tx) async {
        await _claimUpload(tx, receiptId);
        final saved = await _savedUpload(tx, receiptId, subject);
        if (saved != null) return saved;
        await _lockBatchRows(tx, operations);
        var total = 0;
        for (final operation in operations) {
          final result = await _applyOp(tx, operation, subject);
          if (result.status != 200) throw _BatchRejected(result);
          total += result.body['applied']! as int;
        }
        await tx.execute(
          'INSERT INTO public.crud_upload_receipts (id, subject, applied) '
          'VALUES (@id, @subject, @applied)',
          {'id': receiptId, 'subject': subject, 'applied': total},
        );
        return total;
      });
    } catch (error) {
      if (attempt == _uploadAttempts || !_retryableSqlState(error)) rethrow;
    }
  }
}

bool _retryableSqlState(Object error) => _sqlState(error) == '40P01' || _sqlState(error) == '40001';

String? _sqlState(Object error) => switch (error) {
  DatabaseQueryException(:final code) => code,
  pg.ServerException(:final code) => code,
  _ => null,
};

Future<void> _claimUpload(CrudSql database, String id) async {
  await database.query(
    'SELECT pg_advisory_xact_lock(hashtextextended(@id, CAST(0 AS bigint)))',
    {'id': id},
  );
}

Future<void> _lockBatchRows(
  CrudSql database,
  List<CrudBatchOp> operations,
) async {
  final keys = [
    for (final operation in operations) (operation.table, operation.id),
  ];
  final unique = {...keys}.toList()
    ..sort((left, right) {
      final table = left.$1.compareTo(right.$1);
      return table == 0 ? left.$2.compareTo(right.$2) : table;
    });
  for (final (table, id) in unique) {
    await database.query(
      'SELECT id FROM ${_public(table)} WHERE id = @id FOR UPDATE',
      {'id': id},
    );
  }
}

String _uploadReceiptId(
  String subject,
  List<CrudBatchOp> operations,
  String? uploadId,
) {
  if (uploadId != null) {
    return _receiptDigest(['id', subject, uploadId]);
  }
  return _receiptDigest([
    'crud',
    subject,
    [
      for (final operation in operations)
        [
          operation.op,
          operation.table,
          operation.id,
          _canonicalOpData(operation.data),
        ],
    ],
  ]);
}

String _receiptDigest(Object? parts) => sha256.convert(utf8.encode(jsonEncode(parts))).toString();

Map<String, Object?>? _canonicalOpData(Map<String, Object?>? data) {
  final canonical = _canonicalValue(data);
  if (canonical is! Map) return null;
  return {
    for (final entry in canonical.entries) '${entry.key}': entry.value,
  };
}

/// Map keys are sorted at every level. List order stays, so two retries of
/// the same edit share a receipt even when object key order differs.
Object? _canonicalValue(Object? value) {
  if (value is Map) {
    final keys = [for (final key in value.keys) '$key']..sort();
    return {for (final key in keys) key: _canonicalValue(value[key])};
  }
  if (value is List) {
    return [for (final item in value) _canonicalValue(item)];
  }
  return value;
}

Future<int?> _savedUpload(CrudSql database, String id, String subject) async {
  final rows = await database.query(
    'SELECT applied FROM public.crud_upload_receipts '
    'WHERE id = @id AND subject = @subject',
    {'id': id, 'subject': subject},
  );
  if (rows.length != 1) return null;
  return rows.single.first as int;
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
    if (state.exists && state.owner != subject) {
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
    'SELECT $selected FROM ${_public(table)} WHERE id = @id',
    {'id': id},
  );
  if (rows.isEmpty) return (exists: false, owner: null);
  return (
    exists: true,
    owner: column == null ? null : rows.first.first as String?,
  );
}

bool _invalidColumnValue(String? code) =>
    code == '22P02' || code == '22007' || code == '22003' || code == '42804';

String _bearer(String? header) {
  if (header == null || !header.startsWith('Bearer ')) {
    throw const JwtException('missing token');
  }
  return header.substring('Bearer '.length);
}

Iterable<String> _statements(String script) sync* {
  final buffer = StringBuffer();
  var quoting = false;
  for (final line in script.split('\n')) {
    if (!quoting && line.trimLeft().startsWith('--')) continue;
    buffer.writeln(line);
    if ('\$\$'.allMatches(line).length.isOdd) quoting = !quoting;
  }
  yield* _splitStatements(buffer.toString());
}

Iterable<String> _splitStatements(String sql) sync* {
  final current = StringBuffer();
  var quoting = false;
  for (var index = 0; index < sql.length; index++) {
    final dollar = index + 1 < sql.length && sql[index] == '\$' && sql[index + 1] == '\$';
    if (dollar) {
      current.write('\$\$');
      quoting = !quoting;
      index++;
      continue;
    }
    if (sql[index] == ';' && !quoting) {
      final statement = current.toString().trim();
      if (statement.isNotEmpty) yield statement;
      current.clear();
      continue;
    }
    current.write(sql[index]);
  }
  final tail = current.toString().trim();
  if (tail.isNotEmpty) yield tail;
}

/// Belong tables a pre-prod demo session may write (neiljaywarner/refuge#1329).
const demoWritableTables = {
  'belong_posts',
  'belong_comments',
  'belong_saved_posts',
  'direct_messages',
  'feature_votes',
  'belong_care_reactions',
};

/// Prefix of the seeded sample saved posts owned by [preProdDemoUserId].
const demoSeedSavedPostPrefix = 'belong-sample-saved-demo-preprod-member-';

/// How long a demo-authored row stays before the next demo upload purges it.
const demoRowRetention = Duration(hours: 24);

/// Why a demo batch is refused, or null when every op is allowed.
///
/// Demo sessions may write only [demoWritableTables]. Ownership of each row is
/// still checked against the caller by the normal owner guards, so a demo
/// session can never change a row owned by a real member. Seeded sample saved
/// posts are shared by every demo visitor and stay read-only.
CrudHttpResult? demoWriteRefusal(
  List<CrudBatchOp> operations, {
  required bool enabled,
}) {
  if (!enabled) {
    return const CrudHttpResult(403, {'error': 'demo session is read-only'});
  }
  for (final operation in operations) {
    if (!demoWritableTables.contains(operation.table)) {
      return const CrudHttpResult(403, {
        'error': 'demo session cannot write this table',
      });
    }
    if (operation.table == 'belong_saved_posts' &&
        operation.id.startsWith(demoSeedSavedPostPrefix)) {
      return const CrudHttpResult(403, {
        'error': 'sample saved posts are read-only for demo sessions',
      });
    }
  }
  return null;
}

/// Deletes demo-authored rows older than [demoRowRetention].
///
/// This is the scheduled-style reset: it runs before each demo upload, so demo
/// posts, comments, saves, and direct messages expire about a day after they
/// were written.
/// Seeded sample rows are never removed. Rows whose timestamp is not an ISO
/// UTC string are left alone.
Future<void> purgeExpiredDemoRows(
  CrudSql database, {
  required DateTime now,
}) async {
  final cutoff = now.toUtc().subtract(demoRowRetention).toIso8601String();
  const isoUtc = r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$';
  const targets = [
    ('belong_posts', 'author_id', 'created_at'),
    ('belong_comments', 'author_id', 'created_at'),
    ('belong_saved_posts', 'user_id', 'saved_at'),
  ];
  for (final (table, owner, stamp) in targets) {
    await database.execute(
      'DELETE FROM public.$table WHERE $owner = @demo AND $stamp ~ @iso '
      'AND $stamp < @cutoff AND id NOT LIKE @seed',
      {
        'demo': preProdDemoUserId,
        'iso': isoUtc,
        'cutoff': cutoff,
        'seed': '$demoSeedSavedPostPrefix%',
      },
    );
  }
  final reactions = await database.query(
    "SELECT to_regclass('public.belong_care_reactions') IS NOT NULL",
    const {},
  );
  if (reactions.single.first == true) {
    await database.execute(
      'DELETE FROM public.belong_care_reactions WHERE user_id = @demo '
      'AND created_at ~ @iso AND created_at < @cutoff',
      {'demo': preProdDemoUserId, 'iso': isoUtc, 'cutoff': cutoff},
    );
  }
  // direct_messages.created_at is timestamptz, set by the server on insert.
  await database.execute(
    'DELETE FROM public.direct_messages WHERE sender_id = @demo '
    'AND created_at < @cutoff::timestamptz',
    {
      'demo': preProdDemoUserId,
      'cutoff': cutoff,
    },
  );
}

/// Applies a demo vote without replacing other members' votes.
///
/// `feature_votes` is one shared tally per feature. The client sends the whole
/// row, so a demo write keeps every stored voter except the demo member and
/// then adds the demo member only when the incoming `voter_ids` includes it.
/// `votes` is recomputed from the merged voter list. A missing row is created
/// with only the demo member when that member voted.
Future<CrudHttpResult> _mergeDemoVote(
  CrudSql database,
  CrudBatchOp operation,
  String subject,
) async {
  final data = operation.data ?? const <String, Object?>{};
  final hasVoters = data.containsKey('voter_ids');
  var rows = await _lockedVote(database, operation.id);
  if (rows.isEmpty) {
    final wanted = hasVoters && _voterIds(data['voter_ids']).contains(subject);
    if (!wanted) return const CrudHttpResult(200, {'applied': 0});
    final inserted = await _executeWrite(
      database,
      'INSERT INTO public.feature_votes (id, votes, voter_ids, updated_at) '
      'VALUES (@id, 1, @voters, @stamp) ON CONFLICT (id) DO NOTHING',
      {
        'id': operation.id,
        'voters': jsonEncode([subject]),
        'stamp': data['updated_at']?.toString() ?? '',
      },
    );
    if (inserted > 0) return const CrudHttpResult(200, {'applied': 1});
    rows = await _lockedVote(database, operation.id);
    if (rows.isEmpty) return const CrudHttpResult(200, {'applied': 0});
  }
  final stored = _voterIds(rows.single.first);
  final wanted = hasVoters
      ? _voterIds(data['voter_ids']).contains(subject)
      : stored.contains(subject);
  final merged = [
    for (final voter in stored)
      if (voter != subject) voter,
    if (wanted) subject,
  ];
  final stamp = data.containsKey('updated_at')
      ? data['updated_at']?.toString() ?? ''
      : rows.single[1]?.toString() ?? '';
  await database.execute(
    'UPDATE public.feature_votes SET votes = @votes, voter_ids = @voters, '
    'updated_at = @stamp WHERE id = @id',
    {
      'id': operation.id,
      'votes': merged.length,
      'voters': jsonEncode(merged),
      'stamp': stamp,
    },
  );
  return const CrudHttpResult(200, {'applied': 1});
}

Future<List<List<Object?>>> _lockedVote(CrudSql database, String id) => database.query(
  'SELECT voter_ids, updated_at FROM public.feature_votes '
  'WHERE id = @id FOR UPDATE',
  {'id': id},
);

List<String> _voterIds(Object? raw) {
  if (raw == null) return const [];
  final decoded = raw is String ? jsonDecode(raw) : raw;
  if (decoded is! List) return const [];
  return [for (final item in decoded) '$item'];
}

/// Creates the per-member care reaction table when the connection may do so.
///
/// The pre-prod app role cannot create tables, so deploy creates this table
/// first. A refused create is ignored and the later write reports the error.
Future<void> _ensureCareReactionsTable(CrudSql database) async {
  try {
    await database.execute(
      'CREATE TABLE IF NOT EXISTS public.belong_care_reactions ('
      'id TEXT PRIMARY KEY, user_id TEXT NOT NULL, post_id TEXT NOT NULL, '
      'reaction_type TEXT NOT NULL, created_at TEXT NOT NULL)',
      const {},
    );
  } on Object {
    // Deploy owns table creation when this role cannot create tables.
  }
}
