import 'dart:convert';
import 'dart:io';

import 'package:refuge_ps_server/server.dart';
import 'package:refuge_ps_server/src/auth/demo_token.dart';
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:refuge_ps_server/src/generated/serverpod.dart' as app;
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import 'integration/test_tools/serverpod_test_tools.dart';

/// Test-only HS256 key material (32 decoded bytes). Not a deployed secret.
const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyEhISE';
final _now = DateTime.utc(2027, 1, 1, 12);

String _tokenFor(String subject) =>
    signPowerSyncBearer(subject: subject, keyB64Url: _key, now: _now);

Map<String, Object?> _put(String table, String id, Map<String, Object?> data) => {
  'op': 'PUT',
  'table': table,
  'id': id,
  'opData': data,
};

Map<String, Object?> _delete(String table, String id) => {
  'op': 'DELETE',
  'table': table,
  'id': id,
};

String _iso(DateTime time) => time.toUtc().toIso8601String();

Set<String> _ids(Object? raw) {
  final decoded = raw is String ? jsonDecode(raw) : raw;
  if (decoded is! List) return {};
  return {for (final item in decoded) '$item'};
}

Map<String, Object?> _post(String author, {DateTime? at}) => {
  'author_id': author,
  'space_key': 'notes',
  'data': jsonEncode({'content': 'hello', 'authorId': author}),
  'created_at': _iso(at ?? _now),
};

Map<String, Object?> _comment(String author, String postId) => {
  'author_id': author,
  'post_id': postId,
  'data': jsonEncode({'content': 'a comment', 'authorId': author}),
  'created_at': _iso(_now),
};

Map<String, Object?> _saved(String user, String postId) => {
  'user_id': user,
  'post_id': postId,
  'data': jsonEncode({'id': postId, 'isSaved': true}),
  'saved_at': _iso(_now),
};

const _belongTablesSql = '''
CREATE TABLE IF NOT EXISTS belong_posts (
  id text PRIMARY KEY, author_id text NOT NULL, space_key text NOT NULL,
  data text NOT NULL, created_at text NOT NULL);
CREATE TABLE IF NOT EXISTS belong_comments (
  id text PRIMARY KEY, author_id text NOT NULL, post_id text NOT NULL,
  parent_comment_id text, data text NOT NULL, created_at text NOT NULL);
CREATE TABLE IF NOT EXISTS belong_saved_posts (
  id text PRIMARY KEY, user_id text NOT NULL, post_id text NOT NULL,
  data text NOT NULL, saved_at text NOT NULL);
CREATE TABLE IF NOT EXISTS feature_votes (
  id text PRIMARY KEY, votes integer NOT NULL, voter_ids text NOT NULL,
  updated_at text NOT NULL);
CREATE TABLE IF NOT EXISTS belong_care_reactions (
  id text PRIMARY KEY, user_id text NOT NULL, post_id text NOT NULL,
  reaction_type text NOT NULL, created_at text NOT NULL);
CREATE TABLE IF NOT EXISTS direct_messages (
  id text PRIMARY KEY, sender_id text NOT NULL, recipient_id text NOT NULL,
  sender_name text NOT NULL, body text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now());
''';

/// Starts the real demo-token and token routes on a loopback port.
Future<int> _startRoutes({
  required String allowPreProdDemo,
}) async {
  final endpoint = ServerConfig(
    port: 0,
    publicScheme: 'http',
    publicHost: 'localhost',
    publicPort: 0,
  );
  final pod = app.Serverpod(
    [],
    config: ServerpodConfig(apiServer: endpoint, webServer: endpoint),
  );
  registerPowerSyncTokenRoute(
    pod,
    projectId: 'demo-project',
    jwtKeyB64Url: _key,
    loadCertificates: () async => throw StateError('no certificate fetch in this test'),
    clock: () => _now,
  );
  registerPreProdDemoTokenRoute(
    pod,
    jwtKeyB64Url: _key,
    allowPreProdDemo: allowPreProdDemo,
    clock: () => _now,
  );
  await pod.start();
  addTearDown(() => pod.shutdown(exitProcess: false));
  return pod.webServer.port!;
}

/// Serves `POST /batch` through [applyBatch] on a loopback port.
Future<int> _startBatch(
  CrudSql database, {
  required bool demoWritesEnabled,
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  addTearDown(() => server.close(force: true));
  server.listen((request) async {
    try {
      final raw = await utf8.decoder.bind(request).join();
      final result = await applyBatch(
        database: database,
        authorization: request.headers.value(HttpHeaders.authorizationHeader),
        rawBody: raw,
        jwtKeyB64Url: _key,
        now: _now,
        demoWritesEnabled: demoWritesEnabled,
      );
      request.response.statusCode = result.status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result.body));
    } on Object catch (error, stack) {
      request.response.statusCode = 500;
      request.response.write('$error\n$stack');
    }
    await request.response.close();
  });
  return server.port;
}

Future<({int status, Map<String, Object?> body})> _call(
  int port,
  String path, {
  String? token,
  Object? body,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(Uri.parse('http://127.0.0.1:$port$path'));
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    request.headers.contentType = ContentType.json;
    if (body != null) request.write(jsonEncode(body));
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    Object? decoded;
    try {
      decoded = raw.isEmpty ? <String, Object?>{} : jsonDecode(raw);
    } on FormatException {
      decoded = {'raw': raw};
    }
    return (
      status: response.statusCode,
      body: decoded is Map ? decoded.cast<String, Object?>() : <String, Object?>{},
    );
  } finally {
    client.close(force: true);
  }
}

Future<int> _rows(CrudSql db, String table, String where, Map<String, Object?> p) async {
  final rows = await db.query('SELECT count(*)::int FROM $table WHERE $where', p);
  return rows.single.single as int;
}

void main() {
  group('demo write policy (unit)', () {
    CrudBatchOp op(String table, String id) =>
        CrudBatchOp(op: 'PUT', table: table, id: id, data: const {});

    test('disabled keeps the demo member read-only', () {
      final refusal = demoWriteRefusal([op('belong_posts', 'p1')], enabled: false);
      expect(refusal?.status, 403);
      expect(refusal?.body, {'error': 'demo session is read-only'});
    });

    test('enabled allows posts, comments, and saves', () {
      for (final table in demoWritableTables) {
        expect(demoWriteRefusal([op(table, 'row-1')], enabled: true), isNull);
      }
    });

    test('enabled allows a demo direct message', () {
      expect(demoWriteRefusal([op('direct_messages', 'dm-1')], enabled: true), isNull);
    });

    test('enabled refuses tables outside the demo write scope', () {
      for (final table in [
        'sanctuary_reflections',
        'sanctuary_spaces',
      ]) {
        final refusal = demoWriteRefusal([op(table, 'row-1')], enabled: true);
        expect(refusal?.status, 403, reason: table);
        expect(refusal?.body, {'error': 'demo session cannot write this table'});
      }
    });

    test('enabled refuses one bad op inside an otherwise valid batch', () {
      final refusal = demoWriteRefusal(
        [op('direct_messages', 'dm-1'), op('sanctuary_spaces', 'v1')],
        enabled: true,
      );
      expect(refusal?.status, 403);
    });

    test('seeded sample saved posts stay read-only', () {
      final refusal = demoWriteRefusal(
        [op('belong_saved_posts', '${demoSeedSavedPostPrefix}01')],
        enabled: true,
      );
      expect(refusal?.status, 403);
    });
  });

  withServerpod('demo writes on real Postgres', (sessionBuilder, endpoints) {
    late CrudSql db;

    setUpAll(() async {
      db = SessionCrudSql(sessionBuilder.build());
      final roles = await db.query(
        "SELECT 1 FROM pg_roles WHERE rolname = 'refuge_app'",
        {},
      );
      if (roles.isEmpty) await db.execute('CREATE ROLE refuge_app', {});
      await bootstrapSanctuaryTables(db);
      // The cached bootstrap does not rerun after a rolled-back test.
      await db.execute(
        'CREATE TABLE IF NOT EXISTS public.crud_upload_receipts ('
        'id TEXT PRIMARY KEY, subject TEXT NOT NULL, applied INTEGER NOT NULL)',
        {},
      );
      for (final statement in _belongTablesSql.split(';')) {
        if (statement.trim().isNotEmpty) await db.execute(statement, {});
      }
    });

    setUp(() async {
      await bootstrapSanctuaryTables(db);
      // The cached bootstrap does not rerun after a rolled-back test.
      await db.execute(
        'CREATE TABLE IF NOT EXISTS public.crud_upload_receipts ('
        'id TEXT PRIMARY KEY, subject TEXT NOT NULL, applied INTEGER NOT NULL)',
        {},
      );
      for (final statement in _belongTablesSql.split(';')) {
        if (statement.trim().isNotEmpty) await db.execute(statement, {});
      }
      for (final table in ['belong_posts', 'belong_comments', 'belong_saved_posts']) {
        await db.execute('DELETE FROM $table', {});
      }
      await db.execute(
        "INSERT INTO belong_posts (id, author_id, space_key, data, created_at) "
        "VALUES ('member-post', 'member-a', 'notes', '{}', @t)",
        {'t': _iso(_now)},
      );
      await db.execute(
        'INSERT INTO belong_saved_posts (id, user_id, post_id, data, saved_at) '
        "VALUES ('${demoSeedSavedPostPrefix}01', @demo, 'member-post', '{}', @t)",
        {'demo': preProdDemoUserId, 't': _iso(_now)},
      );
    });

    Future<({int status, Map<String, Object?> body})> batch(
      int port,
      String? token,
      List<Map<String, Object?>> crud, {
      String? uploadId,
    }) => _call(port, '/batch', token: token, body: {'uploadId': ?uploadId, 'crud': crud});

    test('demo-token sign-in works and the demo session writes its own rows', () async {
      final authPort = await _startRoutes(allowPreProdDemo: 'true');
      final minted = await _call(authPort, '/api/auth/demo-token');
      expect(minted.status, 200);
      expect(minted.body['userId'], preProdDemoUserId);
      final token = minted.body['token']! as String;
      final port = await _startBatch(db, demoWritesEnabled: true);

      final posted = await batch(port, token, [
        _put('belong_posts', 'demo-post-1', _post(preProdDemoUserId)),
      ], uploadId: 'demo-1');
      expect(posted.status, 200, reason: '${posted.body}');
      final commented = await batch(port, token, [
        _put('belong_comments', 'demo-comment-1', _comment(preProdDemoUserId, 'demo-post-1')),
      ], uploadId: 'demo-2');
      expect(commented.status, 200, reason: '${commented.body}');
      final saved = await batch(port, token, [
        _put(
          'belong_saved_posts',
          'demo-saved-1',
          _saved(preProdDemoUserId, 'member-post'),
        ),
      ], uploadId: 'demo-3');
      expect(saved.status, 200, reason: '${saved.body}');

      expect(
        await _rows(db, 'belong_posts', 'id = @id AND author_id = @a', {
          'id': 'demo-post-1',
          'a': preProdDemoUserId,
        }),
        1,
      );
      expect(await _rows(db, 'belong_comments', 'id = @id', {'id': 'demo-comment-1'}), 1);
      expect(await _rows(db, 'belong_saved_posts', 'id = @id', {'id': 'demo-saved-1'}), 1);

      final edited = await batch(port, token, [
        {
          'op': 'PATCH',
          'table': 'belong_posts',
          'id': 'demo-post-1',
          'opData': {'space_key': 'study'},
        },
      ], uploadId: 'demo-4');
      expect(edited.status, 200);
      final removed = await batch(port, token, [
        _delete('belong_comments', 'demo-comment-1'),
      ], uploadId: 'demo-5');
      expect(removed.status, 200);
      expect(await _rows(db, 'belong_comments', 'id = @id', {'id': 'demo-comment-1'}), 0);
    });

    test('a demo session cannot edit or delete another user rows', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final token = _tokenFor(preProdDemoUserId);
      final steal = await batch(port, token, [
        _put('belong_posts', 'member-post', _post(preProdDemoUserId)),
      ], uploadId: 'steal-1');
      expect(steal.status, 403, reason: '${steal.body}');
      final patch = await batch(port, token, [
        {
          'op': 'PATCH',
          'table': 'belong_posts',
          'id': 'member-post',
          'opData': {'space_key': 'study'},
        },
      ], uploadId: 'steal-2');
      expect(patch.status, anyOf(200, 403), reason: '${patch.body}');
      if (patch.status == 200) expect(patch.body, {'applied': 0});
      final remove = await batch(port, token, [
        _delete('belong_posts', 'member-post'),
      ], uploadId: 'steal-3');
      expect(remove.body['applied'] ?? 0, 0);
      final forged = await batch(port, token, [
        _put('belong_posts', 'forged-post', _post('member-a')),
      ], uploadId: 'steal-4');
      expect(forged.status, 403);

      final rows = await db.query(
        "SELECT author_id, space_key FROM belong_posts WHERE id = 'member-post'",
        {},
      );
      expect(rows.single, ['member-a', 'notes']);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'forged-post'}), 0);
    });

    test('a real member cannot edit demo rows', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final demo = _tokenFor(preProdDemoUserId);
      await batch(port, demo, [
        _put('belong_posts', 'demo-post-2', _post(preProdDemoUserId)),
      ], uploadId: 'member-1');
      final member = await batch(port, _tokenFor('member-a'), [
        _delete('belong_posts', 'demo-post-2'),
      ], uploadId: 'member-2');
      expect(member.body['applied'] ?? 0, 0);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'demo-post-2'}), 1);

      final seed = await batch(port, demo, [
        _delete('belong_saved_posts', '${demoSeedSavedPostPrefix}01'),
      ], uploadId: 'member-4');
      expect(seed.status, 403);
      expect(
        await _rows(db, 'belong_saved_posts', 'id = @id', {
          'id': '${demoSeedSavedPostPrefix}01',
        }),
        1,
      );
    });

    test('a demo session writes, edits, and deletes only its own direct messages', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final demo = _tokenFor(preProdDemoUserId);
      final sent = await batch(port, demo, [
        _put('direct_messages', 'demo-dm-1', {
          'sender_id': preProdDemoUserId,
          'recipient_id': 'member-a',
          'sender_name': 'Demo',
          'body': 'hello from demo',
        }),
      ], uploadId: 'dm-1');
      expect(sent.status, 200, reason: '${sent.body}');
      expect(await _rows(db, 'direct_messages', 'id = @id', {'id': 'demo-dm-1'}), 1);

      final edited = await batch(port, demo, [
        {
          'op': 'PATCH',
          'table': 'direct_messages',
          'id': 'demo-dm-1',
          'opData': {'body': 'edited by demo'},
        },
      ], uploadId: 'dm-2');
      expect(edited.status, 200, reason: '${edited.body}');
      final body = await db.query(
        "SELECT body FROM direct_messages WHERE id = 'demo-dm-1'",
        {},
      );
      expect(body.single.single, 'edited by demo');

      final removed = await batch(port, demo, [
        _delete('direct_messages', 'demo-dm-1'),
      ], uploadId: 'dm-3');
      expect(removed.status, 200, reason: '${removed.body}');
      expect(await _rows(db, 'direct_messages', 'id = @id', {'id': 'demo-dm-1'}), 0);
    });

    test('a demo session cannot change or forge another sender direct message', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      await db.execute(
        'INSERT INTO direct_messages (id, sender_id, recipient_id, sender_name, body) '
        "VALUES ('member-dm-1', 'member-a', 'member-b', 'Member', 'private')",
        {},
      );
      final demo = _tokenFor(preProdDemoUserId);
      final steal = await batch(port, demo, [
        _put('direct_messages', 'member-dm-1', {
          'sender_id': preProdDemoUserId,
          'recipient_id': 'member-b',
          'sender_name': 'Demo',
          'body': 'stolen',
        }),
      ], uploadId: 'dm-steal-1');
      expect(steal.status, 403, reason: '${steal.body}');
      final patch = await batch(port, demo, [
        {
          'op': 'PATCH',
          'table': 'direct_messages',
          'id': 'member-dm-1',
          'opData': {'body': 'changed'},
        },
      ], uploadId: 'dm-steal-2');
      if (patch.status == 200) expect(patch.body, {'applied': 0});
      final remove = await batch(port, demo, [
        _delete('direct_messages', 'member-dm-1'),
      ], uploadId: 'dm-steal-3');
      expect(remove.body['applied'] ?? 0, 0);
      final forged = await batch(port, demo, [
        _put('direct_messages', 'forged-dm', {
          'sender_id': 'member-a',
          'recipient_id': 'member-b',
          'sender_name': 'Member',
          'body': 'forged',
        }),
      ], uploadId: 'dm-steal-4');
      expect(forged.status, 403, reason: '${forged.body}');

      final rows = await db.query(
        "SELECT sender_id, body FROM direct_messages WHERE id = 'member-dm-1'",
        {},
      );
      expect(rows.single, ['member-a', 'private']);
      expect(await _rows(db, 'direct_messages', 'id = @id', {'id': 'forged-dm'}), 0);
    });

    test('demo direct messages older than the retention window are purged', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      await db.execute(
        'INSERT INTO direct_messages '
        '(id, sender_id, recipient_id, sender_name, body, created_at) VALUES '
        "('old-demo-dm', @demo, 'member-a', 'Demo', 'old', @old), "
        "('recent-demo-dm', @demo, 'member-a', 'Demo', 'recent', @recent), "
        "('old-member-dm', 'member-a', 'member-b', 'Member', 'keep', @old)",
        {
          'demo': preProdDemoUserId,
          'old': _now.subtract(const Duration(hours: 30)).toIso8601String(),
          'recent': _now.subtract(const Duration(hours: 2)).toIso8601String(),
        },
      );
      final result = await batch(port, _tokenFor(preProdDemoUserId), [
        _put('belong_posts', 'demo-post-dm-purge', _post(preProdDemoUserId)),
      ], uploadId: 'dm-purge-1');
      expect(result.status, 200, reason: '${result.body}');
      expect(await _rows(db, 'direct_messages', 'id = @id', {'id': 'old-demo-dm'}), 0);
      expect(await _rows(db, 'direct_messages', 'id = @id', {'id': 'recent-demo-dm'}), 1);
      expect(await _rows(db, 'direct_messages', 'id = @id', {'id': 'old-member-dm'}), 1);
    });

    test('a demo vote changes only the demo member in a shared tally', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      await db.execute(
        'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) '
        "VALUES ('planned-shared', 2, '[\"member-a\",\"member-b\"]', @t)",
        {'t': _iso(_now)},
      );
      final demo = _tokenFor(preProdDemoUserId);
      final voted = await batch(port, demo, [
        _put('feature_votes', 'planned-shared', {
          'votes': 1,
          'voter_ids': '["demo-preprod-member"]',
          'updated_at': _iso(_now),
        }),
      ], uploadId: 'vote-1');
      expect(voted.status, 200, reason: '${voted.body}');
      var row = await db.query(
        "SELECT votes, voter_ids FROM feature_votes WHERE id = 'planned-shared'",
        {},
      );
      expect(row.single.first, 3);
      expect(_ids(row.single[1]), {'member-a', 'member-b', preProdDemoUserId});

      final removed = await batch(port, demo, [
        _put('feature_votes', 'planned-shared', {
          'votes': 0,
          'voter_ids': '[]',
          'updated_at': _iso(_now),
        }),
      ], uploadId: 'vote-2');
      expect(removed.status, 200, reason: '${removed.body}');
      row = await db.query(
        "SELECT votes, voter_ids FROM feature_votes WHERE id = 'planned-shared'",
        {},
      );
      expect(row.single.first, 2);
      expect(_ids(row.single[1]), {'member-a', 'member-b'});

      final deleted = await batch(port, demo, [
        _delete('feature_votes', 'planned-shared'),
      ], uploadId: 'vote-3');
      expect(deleted.status, 403);
      expect(await _rows(db, 'feature_votes', 'id = @id', {'id': 'planned-shared'}), 1);
    });

    test('a partial demo vote PATCH keeps the stored demo vote and timestamp', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      await db.execute(
        'INSERT INTO feature_votes (id, votes, voter_ids, updated_at) '
        "VALUES ('planned-partial', 2, '[\"member-a\",\"demo-preprod-member\"]', @t)",
        {'t': _iso(_now)},
      );
      final demo = _tokenFor(preProdDemoUserId);
      final patched = await batch(port, demo, [
        {
          'op': 'PATCH',
          'table': 'feature_votes',
          'id': 'planned-partial',
          'opData': {'votes': 9},
        },
      ], uploadId: 'vote-partial');
      expect(patched.status, 200, reason: '${patched.body}');
      final row = await db.query(
        "SELECT votes, voter_ids, updated_at FROM feature_votes WHERE id = 'planned-partial'",
        {},
      );
      expect(row.single.first, 2);
      expect(_ids(row.single[1]), {'member-a', preProdDemoUserId});
      expect(row.single[2], _iso(_now));
    });

    test('a demo session writes and deletes only its own care reaction', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final demo = _tokenFor(preProdDemoUserId);
      final saved = await batch(port, demo, [
        _put('belong_care_reactions', 'demo-reaction-1', {
          'user_id': preProdDemoUserId,
          'post_id': 'member-post',
          'reaction_type': 'praying',
          'created_at': _iso(_now),
        }),
      ], uploadId: 'react-1');
      expect(saved.status, 200, reason: '${saved.body}');
      expect(
        await _rows(db, 'belong_care_reactions', 'id = @id', {'id': 'demo-reaction-1'}),
        1,
      );
      final removed = await batch(port, demo, [
        _delete('belong_care_reactions', 'demo-reaction-1'),
      ], uploadId: 'react-2');
      expect(removed.status, 200, reason: '${removed.body}');
      expect(
        await _rows(db, 'belong_care_reactions', 'id = @id', {'id': 'demo-reaction-1'}),
        0,
      );
    });

    test('a demo session cannot change or forge another member care reaction', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      await db.execute(
        'INSERT INTO belong_care_reactions '
        '(id, user_id, post_id, reaction_type, created_at) '
        "VALUES ('member-reaction-1', 'member-a', 'member-post', 'praying', @t)",
        {'t': _iso(_now)},
      );
      final demo = _tokenFor(preProdDemoUserId);
      final steal = await batch(port, demo, [
        _put('belong_care_reactions', 'member-reaction-1', {
          'user_id': preProdDemoUserId,
          'post_id': 'member-post',
          'reaction_type': 'support',
          'created_at': _iso(_now),
        }),
      ], uploadId: 'react-steal-1');
      expect(steal.status, 403, reason: '${steal.body}');
      final remove = await batch(port, demo, [
        _delete('belong_care_reactions', 'member-reaction-1'),
      ], uploadId: 'react-steal-2');
      expect(remove.status, anyOf(200, 403));
      final forged = await batch(port, demo, [
        _put('belong_care_reactions', 'forged-reaction', {
          'user_id': 'member-a',
          'post_id': 'member-post',
          'reaction_type': 'praying',
          'created_at': _iso(_now),
        }),
      ], uploadId: 'react-steal-3');
      expect(forged.status, 403, reason: '${forged.body}');
      final row = await db.query(
        "SELECT user_id, reaction_type FROM belong_care_reactions WHERE id = 'member-reaction-1'",
        {},
      );
      expect(row.single, ['member-a', 'praying']);
      expect(
        await _rows(db, 'belong_care_reactions', 'id = @id', {'id': 'forged-reaction'}),
        0,
      );
    });

    test('unauthenticated /batch gets 401', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final none = await batch(port, null, [
        _put('belong_posts', 'anon-post', _post(preProdDemoUserId)),
      ]);
      expect(none.status, 401);
      final bad = await batch(port, 'not-a-token', [
        _put('belong_posts', 'anon-post', _post(preProdDemoUserId)),
      ]);
      expect(bad.status, 401);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'anon-post'}), 0);
    });

    test('demo writes and the demo endpoint are off when ALLOW_PREPROD_DEMO is off', () async {
      final authPort = await _startRoutes(allowPreProdDemo: 'false');
      final minted = await _call(authPort, '/api/auth/demo-token');
      expect(minted.status, 404);
      final port = await _startBatch(db, demoWritesEnabled: false);
      final refused = await batch(port, _tokenFor(preProdDemoUserId), [
        _put('belong_posts', 'demo-off-post', _post(preProdDemoUserId)),
      ], uploadId: 'off-1');
      expect(refused.status, 403);
      expect(refused.body, {'error': 'demo session is read-only'});
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'demo-off-post'}), 0);
    });

    test('real member writes still work while demo writes are enabled', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final result = await batch(port, _tokenFor('member-b'), [
        _put('belong_posts', 'member-b-post', _post('member-b')),
      ], uploadId: 'real-1');
      expect(result.status, 200);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'member-b-post'}), 1);
    });

    test('demo rows older than the retention window are purged on the next demo upload', () async {
      final port = await _startBatch(db, demoWritesEnabled: true);
      final old = _now.subtract(const Duration(hours: 30));
      final recent = _now.subtract(const Duration(hours: 2));
      for (final (id, at) in [('old-demo', old), ('recent-demo', recent)]) {
        await db.execute(
          'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) '
          "VALUES (@id, @a, 'notes', '{}', @t)",
          {'id': id, 'a': preProdDemoUserId, 't': _iso(at)},
        );
      }
      await db.execute(
        'INSERT INTO belong_posts (id, author_id, space_key, data, created_at) '
        "VALUES ('old-member', 'member-a', 'notes', '{}', @t)",
        {'t': _iso(old)},
      );
      final result = await batch(port, _tokenFor(preProdDemoUserId), [
        _put('belong_posts', 'demo-post-3', _post(preProdDemoUserId)),
      ], uploadId: 'purge-1');
      expect(result.status, 200);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'old-demo'}), 0);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'recent-demo'}), 1);
      expect(await _rows(db, 'belong_posts', 'id = @id', {'id': 'old-member'}), 1);
      expect(
        await _rows(db, 'belong_saved_posts', 'id = @id', {
          'id': '${demoSeedSavedPostPrefix}01',
        }),
        1,
      );
    });
  });
}
