import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:postgres/postgres.dart' as pg;
import 'package:refuge_ps_server/src/crud/crud_gateway.dart';
import 'package:refuge_ps_server/src/crud/powersync_bearer.dart';
import 'package:refuge_ps_server/src/web/routes/crud_route.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

import 'integration/test_tools/serverpod_test_tools.dart';

const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyEhISE';
const _shortKey = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';
final _now = DateTime.utc(2026, 12, 6, 12);

void main() {
  String tokenFor(String subject) => signPowerSyncBearer(
    subject: subject,
    keyB64Url: _key,
    now: _now,
  );

  test('allowlist and owner columns match the gateway', () {
    expect(allowedTables, {
      'sanctuary_spaces',
      'sanctuary_reflections',
      'sanctuary_comments',
      'direct_messages',
      'feature_votes',
      'belong_saved_posts',
      'auxano_lesson_progress',
      'auxano_lesson_reflections',
      'belong_posts',
      'belong_comments',
      'belong_care_reactions',
    });
    expect(ownerColumn('belong_posts'), 'author_id');
    expect(ownerColumn('belong_comments'), 'author_id');
    expect(ownerColumn('belong_care_reactions'), 'user_id');
    expect(ownerColumn('belong_saved_posts'), 'user_id');
    expect(ownerColumn('feature_votes'), isNull);
    expect(ownerColumn('sanctuary_reflections'), 'author_id');
    expect(ownerColumn('sanctuary_comments'), 'author_id');
    expect(ownerColumn('direct_messages'), 'sender_id');
    expect(ownerColumn('sanctuary_spaces'), isNull);
    expect(() => ownerColumn('not_a_table'), throwsArgumentError);
  });

  test('upsert sql conflicts on id and guards the owner column', () {
    final reflection = planUpsert(
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      subject: 'maya',
      values: _reflection(),
    );
    expect(reflection.sql, contains('ON CONFLICT (id) DO UPDATE'));
    expect(
      reflection.sql,
      contains('sanctuary_reflections.author_id = @subject'),
    );
    final comment = planUpsert(
      table: 'sanctuary_comments',
      id: 'comment-1',
      subject: 'maya',
      values: _comment(),
    );
    expect(comment.sql, contains('sanctuary_comments.author_id = @subject'));
    final message = planUpsert(
      table: 'direct_messages',
      id: 'dm-1',
      subject: 'maya',
      values: _message(),
    );
    expect(message.sql, contains('direct_messages.sender_id = @subject'));
    final space = planUpsert(
      table: 'sanctuary_spaces',
      id: 'space-1',
      subject: 'maya',
      values: _space(),
    );
    expect(space.sql, contains('ON CONFLICT (id) DO UPDATE'));
    expect(space.sql, isNot(contains('@subject')));
    expect(
      () => planUpsert(
        table: 'direct_messages',
        id: 'dm-1',
        subject: 'alex',
        values: _message(),
      ),
      throwsA(isA<OwnershipException>()),
    );
  });

  test('patch sql keeps omitted columns and checks ownership', () {
    expect(
      isFullRow('sanctuary_reflections', const {'body': 'Edited'}),
      isFalse,
    );
    final plan = planPatch(
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      subject: 'maya',
      values: const {'body': 'Edited'},
    );
    expect(
      plan.sql,
      'UPDATE public.sanctuary_reflections SET body = @body '
      'WHERE id = @id AND public.sanctuary_reflections.author_id = @subject',
    );
    expect(plan.parameters, {
      'id': 'reflection-1',
      'subject': 'maya',
      'body': 'Edited',
    });
    final deletion = planDelete(
      table: 'direct_messages',
      id: 'dm-1',
      subject: 'maya',
    );
    expect(
      deletion.sql,
      'DELETE FROM public.direct_messages WHERE id = @id AND sender_id = @subject',
    );
    expect(
      planDelete(table: 'sanctuary_spaces', id: 'space-1', subject: 'maya').sql,
      'DELETE FROM public.sanctuary_spaces WHERE id = @id',
    );
  });

  test('the additive schema creates the four tables and drops nothing', () {
    final sql = loadSanctuarySchema().toLowerCase();
    expect(sql, contains('create table if not exists public.sanctuary_spaces'));
    expect(
      sql,
      contains('create table if not exists public.sanctuary_reflections'),
    );
    expect(
      sql,
      contains('create table if not exists public.sanctuary_comments'),
    );
    expect(sql, contains('create table if not exists public.direct_messages'));
    expect(
      sql,
      contains('create table if not exists public.crud_upload_receipts'),
    );
    expect(
      sql,
      contains(
        'grant select, insert, update, delete on public.sanctuary_spaces',
      ),
    );
    expect(
      sql,
      contains('grant select, insert on public.crud_upload_receipts'),
    );
    expect(
      sql,
      contains(
        'revoke update, delete, truncate on public.crud_upload_receipts',
      ),
    );
    expect(
      sql,
      contains(
        'alter publication powersync add table public.sanctuary_spaces',
      ),
    );
    expect(sql, contains("public.sanctuary_spaces'::regclass"));
    expect(sql, contains('puballtables'));
    expect(sql, contains('pg_publication_namespace'));
    expect(
      sql,
      contains(
        'alter table public.crud_upload_receipts owner to refuge_admin',
      ),
    );
    expect(sql, contains('to_regclass'));
    expect(sql, contains('powersync already publishes crud_upload_receipts'));
    final receipts = sql.indexOf(
      'create table if not exists public.crud_upload_receipts',
    );
    expect(sql.indexOf('puballtables'), lessThan(receipts));
    expect(
      sql,
      contains('grant select on public.direct_messages to powersync_role'),
    );
    expect(sql, isNot(contains('drop table')));
    expect(sql, isNot(contains('app_users')));
  });

  test('the schema is embedded and matches the additive sql file', () {
    final checkedIn = File('sql/sanctuary_crud.sql').readAsStringSync();
    final origin = Directory.current;
    final empty = Directory.systemTemp.createTempSync('crud-schema');
    addTearDown(() {
      Directory.current = origin;
      empty.deleteSync(recursive: true);
    });
    Directory.current = empty.path;
    expect(loadSanctuarySchema(), checkedIn);
  });

  test('an external password and database name are used whole', () {
    final endpoint = _publicationEndpoint(
      host: 'db.example',
      port: 5432,
      database: 'refuge_ps_generated',
      username: 'postgres',
      password: 'test:only',
      unix: false,
    );
    expect(endpoint.password, 'test:only');
    expect(endpoint.database, 'refuge_ps_generated');
    expect(endpoint.isUnixSocket, isFalse);
    expect(
      _unixSocketFile('/var/lib/pgdata', '../run', 5433),
      '/var/lib/run/.s.PGSQL.5433',
    );
    expect(
      _adapterPort(tcp: true, configuredPort: 55432, serverPort: 5432),
      55432,
    );
    expect(
      _adapterPort(tcp: true, configuredPort: 0, serverPort: 5432),
      5432,
    );
    expect(
      _adapterPort(tcp: false, configuredPort: 55432, serverPort: 5433),
      5433,
    );
    expect(_connectableSocket('/tmp/.s.PGSQL.5432'), '/tmp/.s.PGSQL.5432');
    final slash = Directory.current.absolute.path.endsWith('/')
        ? Directory.current.absolute.path
        : '${Directory.current.absolute.path}/';
    final room = 107 - utf8.encode(slash).length;
    expect(room, greaterThan(0));
    final exact = '$slash${'p' * room}';
    final wide = '$slash${'p' * (room - 1)}é';
    expect(utf8.encode(exact).length, 107);
    expect(wide.length, exact.length);
    expect(utf8.encode(wide).length, 108);
    expect(_connectableSocket(exact), exact);
    expect(_connectableSocket(wide), isNot(wide));
    expect(
      utf8.encode(_connectableSocket(wide)).length,
      lessThanOrEqualTo(107),
    );
    final current = Directory.current.absolute.path;
    final absolute = '$current/${'nested/' * 12}.s.PGSQL.5432';
    expect(utf8.encode(absolute).length, greaterThan(107));
    final host = _connectableSocket(absolute);
    expect(host.startsWith('/'), isFalse);
    expect(utf8.encode(host).length, lessThanOrEqualTo(107));
    expect(host, endsWith('.s.PGSQL.5432'));
  });

  test('a token expires at the exp second and stays valid before it', () {
    final atExpiry = signPowerSyncBearer(
      subject: 'maya',
      keyB64Url: _key,
      now: _now,
      ttl: Duration.zero,
    );
    expect(
      () => verifyPowerSyncBearer(token: atExpiry, keyB64Url: _key, now: _now),
      throwsA(isA<JwtException>()),
    );
    final stillValid = signPowerSyncBearer(
      subject: 'maya',
      keyB64Url: _key,
      now: _now,
      ttl: const Duration(seconds: 1),
    );
    expect(
      verifyPowerSyncBearer(
        token: stillValid,
        keyB64Url: _key,
        now: _now,
      ).subject,
      'maya',
    );
    final claims = {
      'sub': 'maya',
      'aud': 'powersync',
      'iat': _now.millisecondsSinceEpoch ~/ 1000,
      'exp': _now.millisecondsSinceEpoch ~/ 1000 + 3600,
    };
    expect(
      verifyPowerSyncBearer(
        token: _signedToken(header: _hs256Header, payload: claims),
        keyB64Url: _key,
        now: _now,
      ).subject,
      'maya',
    );
    expect(
      () => verifyPowerSyncBearer(
        token: _signedToken(
          header: _hs256Header,
          payload: {
            ...claims,
            'nbf': _now.millisecondsSinceEpoch ~/ 1000 + 30,
          },
        ),
        keyB64Url: _key,
        now: _now,
      ),
      throwsA(isA<JwtException>()),
    );
    expect(
      verifyPowerSyncBearer(
        token: _signedToken(
          header: _hs256Header,
          payload: {...claims, 'nbf': _now.millisecondsSinceEpoch ~/ 1000},
        ),
        keyB64Url: _key,
        now: _now,
      ).subject,
      'maya',
    );
    expect(
      verifyPowerSyncBearer(
        token: _signedToken(
          header: _hs256Header,
          payload: {
            ...claims,
            'aud': <String>['powersync'],
          },
        ),
        keyB64Url: _key,
        now: _now,
      ).subject,
      'maya',
    );
    expect(
      () => verifyPowerSyncBearer(
        token: _signedToken(
          header: _hs256Header,
          payload: {
            ...claims,
            'aud': <String>['other'],
          },
        ),
        keyB64Url: _key,
        now: _now,
      ),
      throwsA(isA<JwtException>()),
    );
  });

  test('the JOSE header must be an object with alg HS256', () {
    final payload = {
      'sub': 'maya',
      'aud': 'powersync',
      'iat': _now.millisecondsSinceEpoch ~/ 1000,
      'exp': _now.millisecondsSinceEpoch ~/ 1000 + 3600,
    };
    expect(
      () => verifyPowerSyncBearer(
        token: _signedToken(
          header: {'alg': 'none', 'typ': 'JWT', 'kid': 'demo'},
          payload: payload,
        ),
        keyB64Url: _key,
        now: _now,
      ),
      throwsA(isA<JwtException>()),
    );
    expect(
      () => verifyPowerSyncBearer(
        token: _signedToken(
          header: {'alg': 'RS256', 'typ': 'JWT', 'kid': 'demo'},
          payload: payload,
        ),
        keyB64Url: _key,
        now: _now,
      ),
      throwsA(isA<JwtException>()),
    );
    final signingInput = '${_b64Part('not-json')}.${_b64Part(payload)}';
    final mac = Hmac(sha256, _keyBytes()).convert(utf8.encode(signingInput));
    final broken = '$signingInput.${_b64Part(mac.bytes)}';
    expect(
      () => verifyPowerSyncBearer(token: broken, keyB64Url: _key, now: _now),
      throwsA(isA<JwtException>()),
    );
    expect(
      () => verifyPowerSyncBearer(
        token: '$signingInput.',
        keyB64Url: _key,
        now: _now,
      ),
      throwsA(isA<JwtException>()),
    );
  });

  test('an empty PowerSync key is refused before a token can be trusted', () {
    expect(
      () => requirePowerSyncKey(null),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(
      () => requirePowerSyncKey(''),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(requirePowerSyncKey(_key), _key);
    expect(
      () => requirePowerSyncKey('not base64!!!'),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(
      () => requirePowerSyncKey('$_key+'),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(
      () => requirePowerSyncKey('$_key/'),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(
      () => requirePowerSyncKey('$_key='),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(
      () => requirePowerSyncKey(_shortKey),
      throwsA(isA<MissingPowerSyncKeyException>()),
    );
    expect(
      () => verifyPowerSyncBearer(
        token: tokenFor('maya'),
        keyB64Url: 'not base64!!!',
        now: _now,
      ),
      throwsA(isA<JwtException>()),
    );
    final forged = signPowerSyncBearer(
      subject: 'maya',
      keyB64Url: '',
      now: _now,
    );
    expect(
      () => verifyPowerSyncBearer(token: forged, keyB64Url: '', now: _now),
      throwsA(isA<JwtException>()),
    );
  });

  test('the batch route accepts only post', () {
    final route = CrudRoute(
      jwtKeyB64Url: _key,
      databaseTarget: crudDatabaseTarget(const {
        'CRUD_ALLOW_DEMO_PASSWORD': 'true',
      }),
    );
    expect(route.methods, {Method.post});
    expect(route.databaseTarget!.database, 'refuge_powersync');
  });

  test('an injected executor does not require database credentials', () {
    final route = CrudRoute(
      jwtKeyB64Url: _key,
      database: const GuardSql(),
    );
    expect(route.database, isA<GuardSql>());
    expect(route.databaseTarget, isNull);
  });

  test('the shared pre-prod demo member stays read-only by default', () async {
    for (final op in [
      _put('sanctuary_spaces', 'space-1', _space()),
      _delete('sanctuary_reflections', 'reflection-1'),
    ]) {
      final result = await applyBatch(
        database: const GuardSql(),
        authorization: 'Bearer ${tokenFor('demo-preprod-member')}',
        rawBody: jsonEncode({
          'crud': [op],
        }),
        jwtKeyB64Url: _key,
        now: _now,
      );
      expect(result.status, 403);
      expect(result.body, {'error': 'demo session is read-only'});
    }
  });

  test('a missing token is 401 before the body is read', () async {
    var read = false;
    final result = await receiveBatch(
      database: const GuardSql(),
      authorization: null,
      readBody: () async {
        read = true;
        return '{}';
      },
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 401);
    expect(read, isFalse);
  });

  test('a chunked body stops once 64 KiB is exceeded', () async {
    var pulled = 0;
    final chunks = [
      List<int>.filled(crudMaxBodyBytes, 0x61),
      const [0x62],
      List<int>.filled(1024, 0x63),
    ];
    final reading = readCrudBody(
      Stream<List<int>>.fromIterable(chunks).map((chunk) {
        pulled++;
        return chunk;
      }),
    );
    await expectLater(reading, throwsA(isA<PayloadTooLargeException>()));
    expect(pulled, 2);
    final result = await receiveBatch(
      database: const GuardSql(),
      authorization: 'Bearer ${tokenFor('maya')}',
      readBody: () => readCrudBody(
        Stream<List<int>>.fromIterable([
          List<int>.filled(crudMaxBodyBytes, 0x61),
          const [0x62],
        ]),
      ),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 413);
    expect(result.body, {'error': 'payload too large'});
  });

  test('invalid utf-8 is 400 and runs no sql', () async {
    final result = await receiveBatch(
      database: const GuardSql(),
      authorization: 'Bearer ${tokenFor('maya')}',
      readBody: () => readCrudBody(Stream.value(const [0xff])),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 400);
  });

  test('a stalled body is 408 and the read is cancelled', () async {
    final controller = StreamController<List<int>>();
    var cancelled = false;
    controller.onCancel = () {
      cancelled = true;
    };
    addTearDown(controller.close);
    controller.add(utf8.encode('{"crud":'));
    final result = await receiveBatch(
      database: const GuardSql(),
      authorization: 'Bearer ${tokenFor('maya')}',
      readBody: () => readCrudBody(
        controller.stream,
        timeout: const Duration(milliseconds: 30),
      ),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 408);
    expect(result.body, {'error': 'request body timeout'});
    expect(cancelled, isTrue);
  });

  test('a token that expires while the body is read is 401', () async {
    final token = signPowerSyncBearer(
      subject: 'maya',
      keyB64Url: _key,
      now: _now,
      ttl: const Duration(seconds: 30),
    );
    var ticks = 0;
    final result = await receiveBatch(
      database: const GuardSql(),
      authorization: 'Bearer $token',
      readBody: () async => jsonEncode({
        'crud': [_put('sanctuary_spaces', 'space-1', _space())],
      }),
      jwtKeyB64Url: _key,
      clock: () {
        ticks++;
        return ticks == 1 ? _now : _now.add(const Duration(seconds: 30));
      },
    );
    expect(ticks, 2);
    expect(result.status, 401);
  });

  test('a non-finite json number is 400 before a receipt is hashed', () async {
    final result = await applyBatch(
      database: const GuardSql(),
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody:
          '{"crud":[{"op":"PUT","table":"sanctuary_spaces","id":"space-1",'
          '"opData":{"title":"t","slug":"s","description":"d",'
          '"sort_order":1e401}}]}',
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 400);
    expect(result.body['error'], 'json number must be finite');
  });

  test('crud writes target the database PowerSync replicates', () async {
    expect(() => crudDatabaseTarget(const {}), throwsStateError);
    final target = crudDatabaseTarget(const {
      'CRUD_ALLOW_DEMO_PASSWORD': 'true',
    });
    expect(target.database, 'refuge_powersync');
    expect(target.username, 'refuge_app');
    expect(target.host, '127.0.0.1');
    expect(target.port, 5432);
    expect(target.password, 'demo-only');
    expect(target.sslMode.name, 'disable');
    expect(
      () => crudDatabaseTarget(const {
        'DATABASE_HOST': 'db.example',
        'CRUD_ALLOW_DEMO_PASSWORD': 'true',
      }),
      throwsStateError,
    );
    expect(
      crudDatabaseTarget(const {
        'DATABASE_HOST': 'localhost',
        'CRUD_ALLOW_DEMO_PASSWORD': 'true',
      }).password,
      'demo-only',
    );
    final remote = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db.example',
      'DATABASE_PASSWORD': 'secret',
    });
    expect(remote.password, 'secret');
    expect(remote.sslMode.name, 'verifyFull');
    final compatible = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db.example',
      'DATABASE_PASSWORD': 'secret',
      'DATABASE_SSLMODE': 'require',
    });
    expect(compatible.sslMode.name, 'require');
    final clear = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db.example',
      'DATABASE_PASSWORD': 'secret',
      'DATABASE_SSLMODE': 'disable',
    });
    expect(clear.sslMode.name, 'disable');
    final shared = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db-a.example',
      'DATABASE_PASSWORD': 'secret',
      'DATABASE_NAME': 'refuge_powersync',
    });
    final same = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db-a.example',
      'DATABASE_PASSWORD': 'secret',
      'DATABASE_NAME': 'refuge_powersync',
    });
    final otherHost = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db-b.example',
      'DATABASE_PASSWORD': 'secret',
      'DATABASE_NAME': 'refuge_powersync',
    });
    final otherPassword = crudDatabaseTarget(const {
      'DATABASE_HOST': 'db-a.example',
      'DATABASE_PASSWORD': 'other-secret',
      'DATABASE_NAME': 'refuge_powersync',
    });
    final firstPool = await connectCrudDatabase(shared);
    final secondPool = await connectCrudDatabase(same);
    final thirdPool = await connectCrudDatabase(otherHost);
    final fourthPool = await connectCrudDatabase(otherPassword);
    expect(identical(firstPool, secondPool), isTrue);
    expect(identical(firstPool, thirdPool), isFalse);
    expect(identical(firstPool, fourthPool), isFalse);
    final compose = File('../../infra/compose.yaml').readAsStringSync();
    expect(compose, contains('@postgres:5432/${target.database}'));
    final scaffold = File('config/development.yaml').readAsStringSync();
    expect(scaffold, contains('port: 8090'));
    expect(scaffold, contains('name: refuge_ps'));
    final route = CrudRoute(
      jwtKeyB64Url: _key,
      databaseTarget: crudDatabaseTarget(const {
        'CRUD_ALLOW_DEMO_PASSWORD': 'true',
      }),
    );
    expect(route.databaseTarget!.database, 'refuge_powersync');
    expect(
      crudDatabaseTarget(const {
        'DATABASE_HOST': 'db.example',
        'DATABASE_PASSWORD': 'secret',
        'DATABASE_NAME': 'refuge_ps',
      }).database,
      'refuge_powersync',
    );
  });

  test('a missing or bad bearer token is 401 and runs no sql', () async {
    final server = await _serve(const GuardSql());
    addTearDown(() => server.close(force: true));
    final missing = await _send(
      server,
      crud: [_put('sanctuary_spaces', 'space-1', _space())],
    );
    expect(missing.statusCode, 401);
    expect(missing.authenticate, 'Bearer');
    expect(crudAuthenticateHeader(401), 'Bearer');
    expect(crudAuthenticateHeader(200), isNull);
    final bad = await _send(
      server,
      token: '${tokenFor('maya')}x',
      crud: [_delete('sanctuary_reflections', 'reflection-1')],
    );
    expect(bad.statusCode, 401);
    expect(bad.authenticate, 'Bearer');
  });

  test(
    'a newline in the upload id does not collide with the subject',
    () async {
      Future<String> receipt(String subject, String uploadId) async {
        final sql = _TraceSql();
        final result = await applyBatch(
          database: sql,
          authorization: 'Bearer ${tokenFor(subject)}',
          rawBody: jsonEncode({
            'uploadId': uploadId,
            'crud': [_put('sanctuary_spaces', 'space-1', _space())],
          }),
          jwtKeyB64Url: _key,
          now: _now,
        );
        expect(result.status, 200);
        return sql.calls
            .firstWhere(
              (call) => call.sql.startsWith(
                'INSERT INTO public.crud_upload_receipts',
              ),
            )
            .id!;
      }

      expect(await receipt('maya\n', 'x'), isNot(await receipt('maya', '\nx')));
    },
  );

  test(
    'nested opData key order does not change the fallback receipt',
    () async {
      Future<String> receipt(Map<String, Object?> meta) async {
        final sql = _TraceSql();
        final result = await applyBatch(
          database: sql,
          authorization: 'Bearer ${tokenFor('maya')}',
          rawBody: jsonEncode({
            'crud': [
              _put('sanctuary_spaces', 'space-1', {
                ..._space(),
                'meta': meta,
              }),
            ],
          }),
          jwtKeyB64Url: _key,
          now: _now,
        );
        expect(result.status, 200);
        return sql.calls
            .firstWhere(
              (call) => call.sql.startsWith(
                'INSERT INTO public.crud_upload_receipts',
              ),
            )
            .id!;
      }

      final forward = await receipt({
        'b': 1,
        'a': [
          2,
          {'z': 1, 'y': 0},
        ],
      });
      final backward = await receipt({
        'a': [
          2,
          {'y': 0, 'z': 1},
        ],
        'b': 1,
      });
      final reordered = await receipt({
        'a': [
          2,
          {'y': 0, 'z': 1},
        ],
        'b': 1,
        'extra': ['q', 'p'],
      });
      expect(forward, backward);
      expect(forward, isNot(reordered));
    },
  );

  test('an unknown table is rejected', () async {
    final server = await _serve(const GuardSql());
    addTearDown(() => server.close(force: true));
    final response = await _send(
      server,
      token: tokenFor('maya'),
      crud: [
        _put('not_a_table', 'row-1', const {'body': 'nope'}),
      ],
    );
    expect(response.statusCode, 400);
    expect(response.body['error'], 'unknown table');
  });

  test('an empty batch and a batch past the limit are 400', () async {
    final server = await _serve(const GuardSql());
    addTearDown(() => server.close(force: true));
    final empty = await _send(server, token: tokenFor('maya'), crud: const []);
    expect(empty.statusCode, 400);
    final oversized = await _send(
      server,
      token: tokenFor('maya'),
      crud: [
        for (var index = 0; index < crudBatchLimit + 1; index++)
          _put('sanctuary_spaces', 'space-$index', _space()),
      ],
    );
    expect(oversized.statusCode, 400);
  });

  test('a full put that loses the ownership race aborts the batch', () async {
    final database = _UpsertRace();
    final result = await applyBatch(
      database: database,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put('sanctuary_reflections', 'reflection-1', _reflection()),
        ],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 403);
    expect(result.body['error'], 'row is owned by someone else');
    expect(database.committed, isFalse);
  });

  test(
    'sanctuary tables are created once, and a failure can be retried',
    () async {
      final sql = _SchemaCounter();
      final first = bootstrapSanctuaryTables(sql);
      final second = bootstrapSanctuaryTables(sql);
      await Future.wait([first, second]);
      expect(sql.executes, 16);

      final failing = _SchemaCounter(failFirst: true);
      await expectLater(bootstrapSanctuaryTables(failing), throwsStateError);
      await bootstrapSanctuaryTables(failing);
      expect(failing.executes, 17);
    },
  );

  test('a put that already matches the stored row writes nothing', () async {
    final database = _ReplaySql(
      conflictDetail: 'Key (id)=(space-1) already exists.',
      stored: const ['quiet', 'Quiet', 'A shared table', 1],
    );
    final result = await applyBatch(
      database: database,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [_put('sanctuary_spaces', 'space-1', _space())],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 200);
    expect(result.body, {'applied': 1});
    expect(database.writes, 0);
    expect(database.committed, isTrue);
  });

  test(
    'a same-id conflict commits only after the savepoint rolls back',
    () async {
      final database = _AbortingUniqueSql();
      final result = await applyBatch(
        database: database,
        authorization: 'Bearer ${tokenFor('maya')}',
        rawBody: jsonEncode({
          'crud': [_put('sanctuary_spaces', 'space-1', _space())],
        }),
        jwtKeyB64Url: _key,
        now: _now,
      );
      expect(result.status, 200);
      expect(result.body, {'applied': 1});
      expect(database.recovered, isTrue);
      expect(database.receipt, isTrue);
    },
  );

  test('a patch of a row inserted for someone else is forbidden', () async {
    final database = _LateOwnerSql(owner: 'alex', body: 'A quiet note');
    final result = await applyBatch(
      database: database,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [
          _patch('sanctuary_reflections', 'reflection-1', const {
            'body': 'A quiet note',
          }),
        ],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 403);
    expect(database.writes, 0);
  });

  test('a patch that matches the caller row writes nothing', () async {
    final database = _LateOwnerSql(owner: 'maya', body: 'A quiet note');
    final result = await applyBatch(
      database: database,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [
          _patch('sanctuary_reflections', 'reflection-1', const {
            'body': 'A quiet note',
          }),
        ],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 200);
    expect(result.body, {'applied': 1});
    expect(database.writes, 0);
  });

  test('a supplied owner is checked before a matching patch returns', () async {
    final mismatch = _LateOwnerSql(owner: 'maya', body: 'A quiet note');
    final rejected = await applyBatch(
      database: mismatch,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [
          _patch('sanctuary_reflections', 'reflection-1', const {
            'author_id': 'alex',
            'body': 'A quiet note',
          }),
        ],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(rejected.status, 403);
    expect(rejected.body['error'], 'author_id must match the caller');
    expect(mismatch.writes, 0);

    final match = _LateOwnerSql(owner: 'maya', body: 'A quiet note');
    final accepted = await applyBatch(
      database: match,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [
          _patch('sanctuary_reflections', 'reflection-1', const {
            'author_id': 'maya',
            'body': 'A quiet note',
          }),
        ],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(accepted.status, 200);
    expect(accepted.body, {'applied': 1});
    expect(match.writes, 0);
  });

  test('a delete of a later same-owner row stays success', () async {
    final same = _VisibleDelete(owner: 'maya');
    final kept = await applyBatch(
      database: same,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [_delete('sanctuary_reflections', 'reflection-1')],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(kept.status, 200);
    expect(kept.body, {'applied': 0});

    final other = _VisibleDelete(owner: 'alex');
    final denied = await applyBatch(
      database: other,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [_delete('sanctuary_reflections', 'reflection-1')],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(denied.status, 403);
    expect(denied.body['error'], 'row is owned by someone else');
  });

  test(
    'a batch claims its upload before writing and locks rows in id order',
    () async {
      final database = _TraceSql();
      final result = await applyBatch(
        database: database,
        authorization: 'Bearer ${tokenFor('maya')}',
        rawBody: jsonEncode({
          'uploadId': 'tx-lock',
          'crud': [
            _patch('sanctuary_spaces', 'space-b', const {'sort_order': 1}),
            _patch('sanctuary_spaces', 'space-a', const {'sort_order': 0}),
          ],
        }),
        jwtKeyB64Url: _key,
        now: _now,
      );
      expect(result.status, 200);
      final claim = database.calls.indexWhere(
        (call) => call.sql.contains('pg_advisory_xact_lock'),
      );
      final saved = database.calls.indexWhere(
        (call) => call.sql.startsWith(
          'SELECT applied FROM public.crud_upload_receipts',
        ),
      );
      final updates = database.calls.indexWhere(
        (call) => call.sql.startsWith('UPDATE'),
      );
      final locks = [
        for (final call in database.calls)
          if (call.sql.contains('FOR UPDATE')) call.id,
      ];
      expect(claim, greaterThanOrEqualTo(0));
      expect(claim, lessThan(saved));
      expect(locks.take(2), ['space-a', 'space-b']);
      expect(
        database.calls.indexWhere(
          (call) => call.sql.contains('FOR UPDATE') && call.id == 'space-b',
        ),
        lessThan(updates),
      );
    },
  );

  test('a raced retry returns the stored count and does not write', () async {
    final gate = _ReceiptGate();
    addTearDown(() {
      if (!gate.releaseWrite.isCompleted) gate.releaseWrite.complete();
    });
    final leader = applyBatch(
      database: _GateSql(gate, leader: true),
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'uploadId': 'tx-race',
        'crud': [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    final opened = await Future.any<Object?>([
      gate.reachedWrite.future,
      leader,
    ]);
    if (opened is CrudHttpResult) {
      fail(
        'leader finished before the write barrier: '
        '${opened.status} ${opened.body}',
      );
    }
    final retry = applyBatch(
      database: _GateSql(gate, leader: false),
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'uploadId': 'tx-race',
        'crud': [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    try {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(gate.secondWrites, 0);
      gate.parentDeleted = true;
    } finally {
      if (!gate.releaseWrite.isCompleted) gate.releaseWrite.complete();
    }
    expect((await leader).status, 200);
    final retried = await retry;
    expect(retried.status, 200);
    expect(retried.body, {'applied': 1});
    expect(gate.secondWrites, 0);
  });

  test('preprovisioned tables are checked without runtime DDL', () async {
    final ready = _SchemaProbe();
    await verifySanctuaryTables(ready);
    expect(ready.ddl, 0);
    expect(ready.probes, 5);
    final missing = _SchemaProbe(missing: 'crud_upload_receipts');
    await expectLater(
      verifySanctuaryTables(missing),
      throwsA(isA<StateError>()),
    );
    expect(missing.ddl, 0);
    expect(missing.probes, 5);
  });

  test('a deadlock is retried and another query error is not', () async {
    final deadlock = _FlakySql('40P01');
    final result = await applyBatch(
      database: deadlock,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [_put('sanctuary_spaces', 'space-1', _space())],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 200);
    expect(deadlock.transactions, 2);

    final syntax = _FlakySql('42601');
    await expectLater(
      applyBatch(
        database: syntax,
        authorization: 'Bearer ${tokenFor('maya')}',
        rawBody: jsonEncode({
          'crud': [_put('sanctuary_spaces', 'space-1', _space())],
        }),
        jwtKeyB64Url: _key,
        now: _now,
      ),
      throwsA(isA<DatabaseQueryException>()),
    );
    expect(syntax.transactions, 1);
  });

  test('a unique conflict owned by another id is 409', () async {
    final database = _ReplaySql(
      conflictDetail: 'Key (slug)=(quiet) already exists.',
      slugOwner: 'space-other',
    );
    final result = await applyBatch(
      database: database,
      authorization: 'Bearer ${tokenFor('maya')}',
      rawBody: jsonEncode({
        'crud': [
          _put('sanctuary_spaces', 'space-kept', _space(slug: 'kept')),
          _put('sanctuary_spaces', 'space-1', _space()),
        ],
      }),
      jwtKeyB64Url: _key,
      now: _now,
    );
    expect(result.status, 409);
    expect(result.body, {'error': 'row conflicts with an existing value'});
    expect(database.committed, isFalse);
  });

  withServerpod('CRUD upload', (sessionBuilder, endpoints) {
    setUpAll(() async {
      await _publicationAdapter(sessionBuilder);
    });

    test('a repeated put stays one row', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      final first = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      final second = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put(
            'sanctuary_reflections',
            'reflection-1',
            _reflection(body: 'A revised note'),
          ),
        ],
      );
      expect(first.statusCode, 200);
      expect(first.body, {'applied': 1});
      expect(second.statusCode, 200);
      expect(second.body, {'applied': 1});
      expect(await _count(opened.database, 'sanctuary_reflections'), 1);
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'A revised note',
      );
    });

    test('another owner cannot overwrite or delete the row', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      final overwrite = await _send(
        opened.server,
        token: tokenFor('alex'),
        crud: [
          _put(
            'sanctuary_reflections',
            'reflection-1',
            _reflection(
              authorId: 'alex',
              authorName: 'Alex',
              body: 'Taken',
            ),
          ),
        ],
      );
      final deleted = await _send(
        opened.server,
        token: tokenFor('alex'),
        crud: [_delete('sanctuary_reflections', 'reflection-1')],
      );
      expect(overwrite.statusCode, 403);
      expect(deleted.statusCode, 403);
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'A quiet note',
      );
    });

    test('delete removes only the caller row', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      await _send(
        opened.server,
        token: tokenFor('alex'),
        crud: [
          _put(
            'sanctuary_reflections',
            'reflection-2',
            _reflection(
              authorId: 'alex',
              authorName: 'Alex',
              body: 'Alex note',
            ),
          ),
        ],
      );
      final deleted = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_delete('sanctuary_reflections', 'reflection-1')],
      );
      final missing = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_delete('sanctuary_reflections', 'reflection-9')],
      );
      expect(deleted.body, {'applied': 1});
      expect(missing.statusCode, 200);
      expect(missing.body, {'applied': 0});
      expect(await _count(opened.database, 'sanctuary_reflections'), 1);
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-2'),
        'Alex note',
      );
    });

    test('partial patch and partial put keep omitted columns', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      final patched = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _patch('sanctuary_reflections', 'reflection-1', const {
            'body': 'Edited',
          }),
        ],
      );
      final partial = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_reflections', 'reflection-1', const {
            'body': 'Edited again',
          }),
        ],
      );
      final insert = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_reflections', 'reflection-new', const {
            'body': 'Missing fields',
          }),
        ],
      );
      expect(patched.statusCode, 200);
      expect(patched.body, {'applied': 1});
      expect(partial.statusCode, 200);
      expect(insert.statusCode, 400);
      expect(
        await _column(
          opened.database,
          'sanctuary_reflections',
          'reflection-1',
          'author_name',
        ),
        'Maya',
      );
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'Edited again',
      );
      expect(await _count(opened.database, 'sanctuary_reflections'), 1);
    });

    test('direct messages and comments delete only the author row', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_comments', 'comment-1', _comment())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('direct_messages', 'dm-1', _message())],
      );
      final commentDenied = await _send(
        opened.server,
        token: tokenFor('jordan'),
        crud: [_delete('sanctuary_comments', 'comment-1')],
      );
      final messageDenied = await _send(
        opened.server,
        token: tokenFor('jordan'),
        crud: [_delete('direct_messages', 'dm-1')],
      );
      expect(commentDenied.statusCode, 403);
      expect(messageDenied.statusCode, 403);
      final commentGone = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_delete('sanctuary_comments', 'comment-1')],
      );
      final messageGone = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_delete('direct_messages', 'dm-1')],
      );
      expect(commentGone.body, {'applied': 1});
      expect(messageGone.body, {'applied': 1});
      expect(await _count(opened.database, 'sanctuary_comments'), 0);
      expect(await _count(opened.database, 'direct_messages'), 0);
    });

    test('a space has no owner, so another member can replace it', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      final replaced = await _send(
        opened.server,
        token: tokenFor('alex'),
        crud: [_put('sanctuary_spaces', 'space-1', _space(title: 'Shared'))],
      );
      expect(replaced.statusCode, 200);
      expect(replaced.body, {'applied': 1});
      expect(await _count(opened.database, 'sanctuary_spaces'), 4);
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-1', 'title'),
        'Shared',
      );
      final deleted = await _send(
        opened.server,
        token: tokenFor('jordan'),
        crud: [_delete('sanctuary_spaces', 'space-1')],
      );
      expect(deleted.body, {'applied': 1});
      expect(await _count(opened.database, 'sanctuary_spaces'), 3);
    });

    test(
      'a delete that other rows still reference is a permanent 409',
      () async {
        final opened = await _open(sessionBuilder);
        await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [_put('sanctuary_spaces', 'space-1', _space())],
        );
        await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
        );
        await _send(
          opened.server,
          token: tokenFor('alex'),
          crud: [
            _put(
              'sanctuary_comments',
              'comment-1',
              _comment(authorId: 'alex', authorName: 'Alex'),
            ),
          ],
        );
        await _send(
          opened.server,
          token: tokenFor('alex'),
          crud: [
            _put(
              'sanctuary_comments',
              'comment-2',
              _comment(
                authorId: 'alex',
                authorName: 'Alex',
                parentCommentId: 'comment-1',
              ),
            ),
          ],
        );
        final reflection = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [_delete('sanctuary_reflections', 'reflection-1')],
        );
        final parent = await _send(
          opened.server,
          token: tokenFor('alex'),
          crud: [_delete('sanctuary_comments', 'comment-1')],
        );
        expect(reflection.statusCode, 409);
        expect(reflection.body, {'error': 'row is still referenced'});
        expect(parent.statusCode, 409);
        expect(parent.body, {'error': 'row is still referenced'});
        expect(await _count(opened.database, 'sanctuary_reflections'), 1);
        expect(await _count(opened.database, 'sanctuary_comments'), 2);
      },
    );

    test('a batch commits every operation together', () async {
      final opened = await _open(sessionBuilder);
      final response = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put('sanctuary_reflections', 'reflection-1', _reflection()),
        ],
      );
      expect(response.statusCode, 200);
      expect(response.body, {'applied': 2});
      expect(await _count(opened.database, 'sanctuary_spaces'), 4);
      expect(await _count(opened.database, 'sanctuary_reflections'), 1);
    });

    test('a mid-batch ownership failure rolls the batch back', () async {
      final opened = await _open(sessionBuilder);
      final response = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put(
            'sanctuary_reflections',
            'reflection-1',
            _reflection(authorId: 'alex', authorName: 'Alex'),
          ),
        ],
      );
      expect(response.statusCode, 403);
      expect(await _count(opened.database, 'sanctuary_spaces'), 3);
      expect(await _count(opened.database, 'sanctuary_reflections'), 0);
    });

    test('a mid-batch foreign key failure rolls the batch back', () async {
      final opened = await _open(sessionBuilder);
      final seeded = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put('sanctuary_reflections', 'reflection-1', _reflection()),
          _put('sanctuary_comments', 'comment-1', _comment()),
        ],
      );
      expect(seeded.statusCode, 200);
      final rejected = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _patch(
            'sanctuary_reflections',
            'reflection-1',
            const {'body': 'Should not stick'},
          ),
          _delete('sanctuary_reflections', 'reflection-1'),
        ],
      );
      expect(rejected.statusCode, 409);
      expect(rejected.body, {'error': 'row is still referenced'});
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'A quiet note',
      );
      expect(await _count(opened.database, 'sanctuary_comments'), 1);
    });

    test(
      'a write that references a missing row is 409 and rolls back',
      () async {
        final opened = await _open(sessionBuilder);
        final rejected = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [
            _put('sanctuary_spaces', 'space-kept', _space(title: 'Kept')),
            _put('sanctuary_reflections', 'reflection-1', _reflection()),
          ],
        );
        expect(rejected.statusCode, 409);
        expect(rejected.body, {'error': 'referenced row is missing'});
        expect(await _count(opened.database, 'sanctuary_spaces'), 3);
      },
    );

    test('a duplicate slug is 409 and rolls the batch back', () async {
      final opened = await _open(sessionBuilder);
      final rejected = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put('sanctuary_spaces', 'space-2', _space(title: 'Also quiet')),
        ],
      );
      expect(rejected.statusCode, 409);
      expect(rejected.body, {'error': 'row conflicts with an existing value'});
      expect(await _count(opened.database, 'sanctuary_spaces'), 3);
    });

    test('replaying the same put keeps one row and applies the rest', () async {
      final opened = await _open(sessionBuilder);
      final first = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      final replay = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put('sanctuary_reflections', 'reflection-1', _reflection()),
        ],
      );
      expect(first.statusCode, 200);
      expect(replay.statusCode, 200);
      expect(replay.body, {'applied': 2});
      expect(await _count(opened.database, 'sanctuary_spaces'), 4);
      expect(await _count(opened.database, 'sanctuary_reflections'), 1);
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-1', 'slug'),
        'quiet',
      );
    });

    test(
      'a slug owned by a different id is 409 and leaves the first row',
      () async {
        final opened = await _open(sessionBuilder);
        await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [_put('sanctuary_spaces', 'space-1', _space())],
        );
        final rejected = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [
            _put('sanctuary_spaces', 'space-kept', _space(slug: 'kept')),
            _put('sanctuary_spaces', 'space-2', _space(title: 'Also quiet')),
          ],
        );
        expect(rejected.statusCode, 409);
        expect(rejected.body, {
          'error': 'row conflicts with an existing value',
        });
        expect(await _count(opened.database, 'sanctuary_spaces'), 4);
        expect(
          await _column(opened.database, 'sanctuary_spaces', 'space-1', 'slug'),
          'quiet',
        );
      },
    );

    test('a null required column is 409 and rolls the batch back', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put('sanctuary_reflections', 'reflection-1', _reflection()),
        ],
      );
      final rejected = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-2', _space(slug: 'kept')),
          _patch('sanctuary_reflections', 'reflection-1', const {'body': null}),
        ],
      );
      expect(rejected.statusCode, 409);
      expect(rejected.body, {'error': 'required column is null'});
      expect(await _count(opened.database, 'sanctuary_spaces'), 4);
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'A quiet note',
      );
    });

    test('a full put clears an omitted parent comment id', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_comments', 'comment-1', _comment()),
          _put(
            'sanctuary_comments',
            'comment-2',
            _comment(parentCommentId: 'comment-1'),
          ),
        ],
      );
      final patched = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _patch('sanctuary_comments', 'comment-2', const {
            'body': 'Edited reply',
          }),
        ],
      );
      expect(patched.statusCode, 200);
      expect(
        await _column(
          opened.database,
          'sanctuary_comments',
          'comment-2',
          'parent_comment_id',
        ),
        'comment-1',
      );
      final cleared = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_comments', 'comment-2', _comment())],
      );
      expect(cleared.statusCode, 200);
      expect(
        await _column(
          opened.database,
          'sanctuary_comments',
          'comment-2',
          'parent_comment_id',
        ),
        isNull,
      );
      final repeated = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_comments', 'comment-2', _comment())],
      );
      expect(repeated.statusCode, 200);
      expect(repeated.body, {'applied': 1});
      expect(
        await _column(
          opened.database,
          'sanctuary_comments',
          'comment-2',
          'parent_comment_id',
        ),
        isNull,
      );
    });

    test('a completed batch retry keeps the final slugs', () async {
      final opened = await _open(sessionBuilder);
      final crud = [
        _put('sanctuary_spaces', 'space-a', _space(slug: 'a', title: 'A')),
        _patch('sanctuary_spaces', 'space-a', const {'slug': 'b'}),
        _put('sanctuary_spaces', 'space-b', _space(slug: 'a', title: 'B')),
      ];
      final first = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: crud,
      );
      expect(first.statusCode, 200);
      expect(first.body, {'applied': 3});
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-a', 'slug'),
        'b',
      );
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-b', 'slug'),
        'a',
      );
      final replay = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: crud,
      );
      expect(replay.statusCode, 200);
      expect(replay.body, {'applied': 3});
      expect(await _count(opened.database, 'sanctuary_spaces'), 5);
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-a', 'slug'),
        'b',
      );
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-b', 'slug'),
        'a',
      );
    });

    test('a completed chunk retry keeps a newer title', () async {
      final opened = await _open(sessionBuilder);
      final original = [
        _put('sanctuary_spaces', 'space-1', _space(title: 'Quiet')),
      ];
      final first = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: original,
      );
      expect(first.statusCode, 200);
      final edited = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _patch('sanctuary_spaces', 'space-1', const {'title': 'Newer'}),
        ],
      );
      expect(edited.statusCode, 200);
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-1', 'title'),
        'Newer',
      );
      final replay = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: original,
      );
      expect(replay.statusCode, 200);
      expect(replay.body, {'applied': 1});
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-1', 'title'),
        'Newer',
      );
    });

    test(
      'another caller with the same upload id writes its own batch',
      () async {
        final opened = await _open(sessionBuilder);
        final quiet = [
          _put('sanctuary_spaces', 'space-shared', _space(title: 'Quiet')),
        ];
        final first = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: quiet,
          uploadId: 'tx-1',
        );
        expect(first.statusCode, 200);
        final other = await _send(
          opened.server,
          token: tokenFor('alex'),
          crud: [
            _put('sanctuary_spaces', 'space-shared', _space(title: 'Loud')),
          ],
          uploadId: 'tx-1',
        );
        expect(other.statusCode, 200);
        expect(
          await _column(
            opened.database,
            'sanctuary_spaces',
            'space-shared',
            'title',
          ),
          'Loud',
        );
        final replay = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: quiet,
          uploadId: 'tx-1',
        );
        expect(replay.statusCode, 200);
        expect(
          await _column(
            opened.database,
            'sanctuary_spaces',
            'space-shared',
            'title',
          ),
          'Loud',
        );
      },
    );

    test('the same upload id does not replace a newer title', () async {
      final opened = await _open(sessionBuilder);
      final original = [
        _put('sanctuary_spaces', 'space-1', _space(title: 'Quiet')),
      ];
      final first = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: original,
        uploadId: 'tx-1',
      );
      expect(first.statusCode, 200);
      final edited = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _patch('sanctuary_spaces', 'space-1', const {'title': 'Newer'}),
        ],
        uploadId: 'tx-edit',
      );
      expect(edited.statusCode, 200);
      final replay = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: original,
        uploadId: 'tx-1',
      );
      expect(replay.statusCode, 200);
      expect(replay.body, {'applied': 1});
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-1', 'title'),
        'Newer',
      );
      final replaced = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space(title: 'Loud')),
        ],
        uploadId: 'tx-1',
      );
      expect(replaced.statusCode, 200);
      expect(
        await _column(opened.database, 'sanctuary_spaces', 'space-1', 'title'),
        'Newer',
      );
    });

    test(
      'a new upload id applies the same batch after the title changes',
      () async {
        final opened = await _open(sessionBuilder);
        final original = [
          _put('sanctuary_spaces', 'space-1', _space(title: 'Quiet')),
        ];
        final first = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: original,
          uploadId: 'tx-1',
        );
        expect(first.statusCode, 200);
        final edited = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: [
            _patch('sanctuary_spaces', 'space-1', const {'title': 'Newer'}),
          ],
          uploadId: 'tx-edit',
        );
        expect(edited.statusCode, 200);
        expect(
          await _column(
            opened.database,
            'sanctuary_spaces',
            'space-1',
            'title',
          ),
          'Newer',
        );
        final again = await _send(
          opened.server,
          token: tokenFor('maya'),
          crud: original,
          uploadId: 'tx-2',
        );
        expect(again.statusCode, 200);
        expect(again.body, {'applied': 1});
        expect(
          await _column(
            opened.database,
            'sanctuary_spaces',
            'space-1',
            'title',
          ),
          'Quiet',
        );
      },
    );

    test('a null parent comment id is stored', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_reflections', 'reflection-1', _reflection())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_comments', 'comment-1', _comment()),
          _put(
            'sanctuary_comments',
            'comment-2',
            _comment(parentCommentId: 'comment-1'),
          ),
        ],
      );
      final cleared = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _patch('sanctuary_comments', 'comment-2', const {
            'parent_comment_id': null,
          }),
        ],
      );
      expect(cleared.statusCode, 200);
      expect(cleared.body, {'applied': 1});
      expect(
        await _column(
          opened.database,
          'sanctuary_comments',
          'comment-2',
          'parent_comment_id',
        ),
        isNull,
      );
    });

    test('a mistyped column is 409 and rolls the batch back', () async {
      final opened = await _open(sessionBuilder);
      final rejected = await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put('sanctuary_spaces', 'space-1', _space()),
          _put(
            'sanctuary_spaces',
            'space-2',
            _space(slug: 'bad', title: 'Bad', sortOrder: 'nope'),
          ),
        ],
      );
      expect(rejected.statusCode, 409);
      expect(rejected.body, {'error': 'invalid column value'});
      expect(await _count(opened.database, 'sanctuary_spaces'), 3);
    });

    test('chunked bodies A then B then A keep the last body', () async {
      final opened = await _open(sessionBuilder);
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [_put('sanctuary_spaces', 'space-1', _space())],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        crud: [
          _put(
            'sanctuary_reflections',
            'reflection-1',
            _reflection(body: 'seed'),
          ),
        ],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        uploadId: 'aba:0',
        crud: [
          _patch('sanctuary_reflections', 'reflection-1', const {'body': 'A'}),
        ],
      );
      await _send(
        opened.server,
        token: tokenFor('maya'),
        uploadId: 'aba:1',
        crud: [
          _patch('sanctuary_reflections', 'reflection-1', const {'body': 'B'}),
        ],
      );
      final replay = await _send(
        opened.server,
        token: tokenFor('maya'),
        uploadId: 'aba:0',
        crud: [
          _patch('sanctuary_reflections', 'reflection-1', const {'body': 'A'}),
        ],
      );
      expect(replay.statusCode, 200);
      expect(replay.body, {'applied': 1});
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'B',
      );
      final last = await _send(
        opened.server,
        token: tokenFor('maya'),
        uploadId: 'aba:2',
        crud: [
          _patch('sanctuary_reflections', 'reflection-1', const {'body': 'A'}),
        ],
      );
      expect(last.statusCode, 200);
      expect(last.body, {'applied': 1});
      expect(
        await _text(opened.database, 'sanctuary_reflections', 'reflection-1'),
        'A',
      );
    });

    test('sort_order 2147483648 is 409 and stores neither row', () async {
      final sql = await _publicationAdapter(sessionBuilder);
      final result = await applyBatch(
        database: sql,
        authorization: 'Bearer ${tokenFor('adapter-user')}',
        rawBody: jsonEncode({
          'uploadId': 'sort-overflow',
          'crud': [
            _put('sanctuary_spaces', 'space-int-ok', _space(slug: 'int-ok')),
            _put(
              'sanctuary_spaces',
              'space-int-over',
              _space(slug: 'int-over', sortOrder: 2147483648),
            ),
          ],
        }),
        jwtKeyB64Url: _key,
        now: _now,
      );
      expect(result.status, 409);
      expect(result.body, {'error': 'invalid column value'});
      final stored = await sql.query(
        'SELECT id FROM sanctuary_spaces WHERE slug IN (@ok, @over)',
        {'ok': 'int-ok', 'over': 'int-over'},
      );
      expect(stored, isEmpty);
    });

    test(
      'a repeated put of the same id stores the row and a receipt',
      () async {
        final sql = await _publicationAdapter(sessionBuilder);
        final session = sessionBuilder.build();
        final live = await session.db.unsafeQuery('SELECT current_database()');
        final seen = await sql.query('SELECT current_database()', const {});
        expect(seen.single.single, live.first[0]);
        final before = await _receipts(sql, 'adapter-user');
        final first = await applyBatch(
          database: sql,
          authorization: 'Bearer ${tokenFor('adapter-user')}',
          rawBody: jsonEncode({
            'uploadId': 'repeat-a',
            'crud': [
              _put(
                'sanctuary_spaces',
                'space-repeat',
                _space(slug: 'repeat-row', title: 'Quiet'),
              ),
            ],
          }),
          jwtKeyB64Url: _key,
          now: _now,
        );
        final second = await applyBatch(
          database: sql,
          authorization: 'Bearer ${tokenFor('adapter-user')}',
          rawBody: jsonEncode({
            'uploadId': 'repeat-b',
            'crud': [
              _put(
                'sanctuary_spaces',
                'space-repeat',
                _space(slug: 'repeat-row', title: 'Loud'),
              ),
            ],
          }),
          jwtKeyB64Url: _key,
          now: _now,
        );
        expect(first.status, 200);
        expect(second.status, 200);
        expect(second.body, {'applied': 1});
        final stored = await sql.query(
          'SELECT title FROM sanctuary_spaces WHERE id = @id',
          {'id': 'space-repeat'},
        );
        expect(stored, [
          ['Loud'],
        ]);
        expect(await _receipts(sql, 'adapter-user'), before + 2);
      },
    );

    test(
      'the publication adapter retries 40P01 and not 42601',
      () async {
        final sql = await _publicationAdapter(sessionBuilder);
        final deadlock = _AdapterFault(
          sql,
          faultSql:
              "DO \$\$ BEGIN RAISE EXCEPTION 'deadlock detected' "
              "USING ERRCODE = '40P01'; END \$\$",
        );
        final result = await applyBatch(
          database: deadlock,
          authorization: 'Bearer ${tokenFor('adapter-user')}',
          rawBody: jsonEncode({
            'uploadId': 'deadlock-1',
            'crud': [
              _put(
                'sanctuary_spaces',
                'space-deadlock',
                _space(slug: 'deadlock', title: 'Held'),
              ),
            ],
          }),
          jwtKeyB64Url: _key,
          now: _now,
        );
        expect(result.status, 200);
        expect(result.body, {'applied': 1});
        expect(deadlock.transactions, 2);
        final stored = await sql.query(
          'SELECT title FROM sanctuary_spaces WHERE id = @id',
          {'id': 'space-deadlock'},
        );
        expect(stored, [
          ['Held'],
        ]);

        final syntax = _AdapterFault(sql, faultSql: 'SELECT (');
        await expectLater(
          applyBatch(
            database: syntax,
            authorization: 'Bearer ${tokenFor('adapter-user')}',
            rawBody: jsonEncode({
              'uploadId': 'syntax-1',
              'crud': [
                _put(
                  'sanctuary_spaces',
                  'space-syntax',
                  _space(slug: 'syntax', title: 'Nope'),
                ),
              ],
            }),
            jwtKeyB64Url: _key,
            now: _now,
          ),
          throwsA(
            isA<pg.ServerException>().having(
              (error) => error.code,
              'code',
              '42601',
            ),
          ),
        );
        expect(syntax.transactions, 1);
        final absent = await sql.query(
          'SELECT id FROM sanctuary_spaces WHERE id = @id',
          {'id': 'space-syntax'},
        );
        expect(absent, isEmpty);
      },
    );
  });
}

Map<String, Object?> _space({
  String title = 'Quiet',
  String slug = 'quiet',
  Object? sortOrder = 1,
}) => {
  'slug': slug,
  'title': title,
  'description': 'A shared table',
  'sort_order': sortOrder,
};

Map<String, Object?> _reflection({
  String authorId = 'maya',
  String authorName = 'Maya',
  String body = 'A quiet note',
}) => {
  'space_id': 'space-1',
  'author_id': authorId,
  'author_name': authorName,
  'body': body,
};

Map<String, Object?> _comment({
  String authorId = 'maya',
  String authorName = 'Maya',
  String? parentCommentId,
}) => {
  'reflection_id': 'reflection-1',
  'author_id': authorId,
  'author_name': authorName,
  'body': 'A reply',
  'parent_comment_id': ?parentCommentId,
};

Map<String, Object?> _message() => {
  'sender_id': 'maya',
  'recipient_id': 'jordan',
  'sender_name': 'Maya',
  'body': 'Just between us',
};

/// Unique violations for one id, with the stored row available after rollback.
final class _ReplaySql implements CrudSql {
  _ReplaySql({
    required this.conflictDetail,
    this.stored = const [],
    this.slugOwner,
  });

  final String conflictDetail;
  final List<Object?> stored;
  final String? slugOwner;
  var committed = false;
  var writes = 0;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    if (sql.contains('ON CONFLICT') && parameters['id'] == 'space-1') {
      writes += 1;
      throw DatabaseUniqueViolationException(
        'duplicate key value violates unique constraint',
        code: '23505',
        detail: conflictDetail,
      );
    }
    return 0;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    if (sql.contains('WHERE slug')) {
      if (parameters['slug'] == 'quiet' && slugOwner != null) {
        return [
          [slugOwner],
        ];
      }
      return const [];
    }
    if (sql.startsWith('SELECT slug,')) {
      return stored.isEmpty ? const [] : [stored];
    }
    if (sql.startsWith('SELECT id ')) {
      return const [
        ['space-1'],
      ];
    }
    return const [];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) async {
    final result = await action(this);
    committed = true;
    return result;
  }
}

/// Counts schema statements. The first statement can fail once.
final class _SchemaCounter implements CrudSql {
  _SchemaCounter({this.failFirst = false});

  final bool failFirst;
  var executes = 0;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    executes += 1;
    if (failFirst && executes == 1) throw StateError('create failed');
    return 0;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async => const [];

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

/// Sees no existing row, then a reflection upsert affects zero rows.
final class _UpsertRace implements CrudSql {
  var committed = false;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async =>
      sql.contains('ON CONFLICT') && sql.contains('sanctuary_reflections') ? 0 : 1;

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async => const [];

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) async {
    final result = await action(this);
    committed = true;
    return result;
  }
}

final class _SqlCall {
  const _SqlCall(this.sql, this.id);

  final String sql;
  final String? id;
}

/// Records statements so a test can see claim, lock, and write order.
final class _TraceSql implements CrudSql {
  final calls = <_SqlCall>[];

  void _record(String sql, Map<String, Object?> parameters) {
    calls.add(_SqlCall(sql, parameters['id'] as String?));
  }

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    _record(sql, parameters);
    return 1;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    _record(sql, parameters);
    return const [];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

/// One upload paused inside its write, and a retry that must wait for it.
final class _ReceiptGate {
  final reachedWrite = Completer<void>();
  final releaseWrite = Completer<void>();
  final unlocked = Completer<void>();
  var locked = false;
  var parentDeleted = false;
  var secondWrites = 0;
  int? applied;
}

final class _GateSql implements CrudSql {
  _GateSql(this.gate, {required this.leader});

  final _ReceiptGate gate;
  final bool leader;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    if (sql.startsWith('INSERT INTO public.crud_upload_receipts')) {
      gate.applied = parameters['applied'] as int;
      return 1;
    }
    if (sql.contains('ON CONFLICT') && sql.contains('sanctuary_reflections')) {
      if (!leader) {
        gate.secondWrites += 1;
        if (gate.parentDeleted) {
          throw DatabaseForeignKeyViolationException(
            'insert or update on table violates foreign key constraint',
            code: '23503',
          );
        }
        return 1;
      }
      if (!gate.reachedWrite.isCompleted) gate.reachedWrite.complete();
      await gate.releaseWrite.future;
      return 1;
    }
    return 0;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    if (sql.contains('pg_advisory_xact_lock')) {
      if (leader) {
        gate.locked = true;
        return const [];
      }
      if (gate.locked) await gate.unlocked.future;
      return const [];
    }
    if (sql.contains('crud_upload_receipts')) {
      final applied = gate.applied;
      if (applied == null) return const [];
      return [
        [applied],
      ];
    }
    return const [];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) async {
    try {
      return await action(this);
    } finally {
      if (leader && !gate.unlocked.isCompleted) gate.unlocked.complete();
    }
  }
}

/// Every DDL statement is denied. Probes of preprovisioned tables succeed.
final class _SchemaProbe implements CrudSql {
  _SchemaProbe({this.missing});

  final String? missing;
  var ddl = 0;
  var probes = 0;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    ddl += 1;
    throw DatabaseQueryException(
      'permission denied for schema public',
      code: '42501',
    );
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    probes += 1;
    final table = sql.split(' ').elementAtOrNull(3);
    if (table != null && table == 'public.$missing') {
      throw DatabaseQueryException('relation does not exist', code: '42P01');
    }
    return const [];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

/// A delete that changes nothing, then a row that is visible afterwards.
final class _VisibleDelete implements CrudSql {
  _VisibleDelete({required this.owner});

  final String owner;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async =>
      sql.startsWith('DELETE') ? 0 : 1;

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    if (sql.startsWith('SELECT author_id')) {
      return [
        [owner],
      ];
    }
    return const [];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

/// Aborts after 23505 until the gateway rolls back to its savepoint.
final class _AbortingUniqueSql implements CrudSql {
  var recovered = false;
  var receipt = false;
  var aborted = false;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    if (sql.startsWith('ROLLBACK TO SAVEPOINT')) {
      recovered = true;
      aborted = false;
      return 0;
    }
    if (aborted) throw StateError('transaction is aborted');
    if (sql.contains('ON CONFLICT') && parameters['id'] == 'space-1') {
      aborted = true;
      throw DatabaseUniqueViolationException(
        'duplicate key value violates unique constraint',
        code: '23505',
        detail: 'Key (id)=(space-1) already exists.',
      );
    }
    if (sql.startsWith('INSERT INTO public.crud_upload_receipts')) {
      receipt = true;
    }
    return 0;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async => const [];

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

/// The row lock misses, then the locked read sees [owner].
final class _LateOwnerSql implements CrudSql {
  _LateOwnerSql({required this.owner, required this.body});

  final String owner;
  final String body;
  var writes = 0;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async {
    if (sql.contains('sanctuary_reflections') &&
        (sql.startsWith('UPDATE') || sql.contains('ON CONFLICT'))) {
      writes += 1;
    }
    return 1;
  }

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async {
    if (sql.startsWith('SELECT author_id,')) {
      return [
        [owner, body],
      ];
    }
    return const [];
  }

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

/// Runs [faultSql] through [PostgresCrudSql] on the first transaction.
final class _AdapterFault implements CrudSql {
  _AdapterFault(this.inner, {required this.faultSql});

  final PostgresCrudSql inner;
  final String faultSql;
  var transactions = 0;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) =>
      inner.execute(sql, parameters);

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) => inner.query(sql, parameters);

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) {
    transactions += 1;
    final attempt = transactions;
    return inner.transaction((tx) async {
      if (attempt == 1) await tx.execute(faultSql, const {});
      return action(tx);
    });
  }
}

/// Fails the first transaction with [code], then applies the batch.
final class _FlakySql implements CrudSql {
  _FlakySql(this.code);

  final String code;
  var transactions = 0;

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) async => 0;

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) async => const [];

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) {
    transactions += 1;
    if (transactions == 1) {
      throw DatabaseQueryException('query failed', code: code);
    }
    return _ReplaySql(
      conflictDetail: 'Key (id)=(space-1) already exists.',
    ).transaction(action);
  }
}

final class GuardSql implements CrudSql {
  const GuardSql();

  @override
  Future<int> execute(String sql, Map<String, Object?> parameters) =>
      throw StateError('unexpected sql');

  @override
  Future<List<List<Object?>>> query(
    String sql,
    Map<String, Object?> parameters,
  ) => throw StateError('unexpected sql');

  @override
  Future<T> transaction<T>(Future<T> Function(CrudSql tx) action) => action(this);
}

Future<({HttpServer server, CrudSql database})> _open(
  TestSessionBuilder sessionBuilder,
) async {
  final database = SessionCrudSql(sessionBuilder.build());
  await bootstrapSanctuaryTables(database);
  final server = await _serve(database);
  addTearDown(() => server.close(force: true));
  return (server: server, database: database);
}

Future<HttpServer> _serve(CrudSql database) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  server.listen((request) async {
    try {
      final raw = await utf8.decoder.bind(request).join();
      final result = await applyBatch(
        database: database,
        authorization: request.headers.value(HttpHeaders.authorizationHeader),
        rawBody: raw,
        jwtKeyB64Url: _key,
        now: _now,
      );
      request.response.statusCode = result.status;
      final challenge = crudAuthenticateHeader(result.status);
      if (challenge != null) {
        request.response.headers.set(
          HttpHeaders.wwwAuthenticateHeader,
          challenge,
        );
      }
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result.body));
      await request.response.close();
    } on Object catch (error, stack) {
      request.response.statusCode = 500;
      request.response.write('$error\n$stack');
      await request.response.close();
    }
  });
  return server;
}

Map<String, Object?> _put(
  String table,
  String id,
  Map<String, Object?> data,
) => {'op': 'PUT', 'table': table, 'id': id, 'opData': data};

Map<String, Object?> _patch(
  String table,
  String id,
  Map<String, Object?> data,
) => {'op': 'PATCH', 'table': table, 'id': id, 'opData': data};

Map<String, Object?> _delete(String table, String id) => {
  'op': 'DELETE',
  'table': table,
  'id': id,
};

Future<({int statusCode, String? authenticate, Map<String, Object?> body})> _send(
  HttpServer server, {
  String? token,
  List<Map<String, Object?>>? crud,
  String? uploadId,
}) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(
      Uri.parse('http://127.0.0.1:${server.port}/batch'),
    );
    if (token != null) {
      request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (crud != null) {
      request.headers.contentType = ContentType.json;
      request.write(
        jsonEncode({
          'uploadId': ?uploadId,
          'crud': crud,
        }),
      );
    }
    final response = await request.close();
    final raw = await utf8.decoder.bind(response).join();
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      fail('HTTP ${response.statusCode} was not JSON: $raw');
    }
    if (decoded is! Map) {
      fail('HTTP ${response.statusCode} was not a JSON object: $raw');
    }
    return (
      statusCode: response.statusCode,
      authenticate: response.headers.value(HttpHeaders.wwwAuthenticateHeader),
      body: decoded.map((key, value) => MapEntry('$key', value)),
    );
  } finally {
    client.close(force: true);
  }
}

Future<int> _count(CrudSql database, String table) async {
  final rows = await database.query('SELECT count(*)::int FROM $table', {});
  return rows.single.single as int;
}

Future<Object?> _text(CrudSql database, String table, String id) =>
    _column(database, table, id, 'body');

Future<Object?> _column(
  CrudSql database,
  String table,
  String id,
  String column,
) async {
  final rows = await database.query(
    'SELECT $column FROM $table WHERE id = @id',
    {'id': id},
  );
  return rows.single.single;
}

pg.Pool<void>? _adapterPool;

Future<PostgresCrudSql> _publicationAdapter(
  TestSessionBuilder sessionBuilder,
) async {
  final existing = _adapterPool;
  if (existing != null) return PostgresCrudSql(existing);
  final session = sessionBuilder.build();
  final configured = session.serverpod.config.database;
  if (configured == null) {
    throw StateError('CRUD adapter tests require a database');
  }
  final endpoint = await _resolvedEndpoint(session, configured);
  final pool = pg.Pool.withEndpoints(
    [endpoint],
    settings: pg.PoolSettings(
      sslMode: configured.requireSsl ? pg.SslMode.verifyFull : pg.SslMode.disable,
    ),
  );
  _adapterPool = pool;
  final sql = PostgresCrudSql(pool);
  addTearDown(() async {
    try {
      await sql.execute(
        "DELETE FROM sanctuary_spaces WHERE id IN "
        "('space-int-ok', 'space-int-over', 'space-repeat', 'space-deadlock')",
        const {},
      );
      await sql.execute(
        'DELETE FROM crud_upload_receipts WHERE subject = @subject',
        const {'subject': 'adapter-user'},
      );
    } finally {
      await pool.close();
      if (identical(_adapterPool, pool)) _adapterPool = null;
    }
  });
  await _ensureRole(sql, 'refuge_app');
  await _ensureRole(sql, 'powersync_role');
  await bootstrapSanctuaryTables(sql);
  return sql;
}

Future<pg.Endpoint> _resolvedEndpoint(
  Session session,
  DatabaseConfig configured,
) async {
  try {
    return await _liveEndpoint(session, configured);
  } on DatabaseQueryException {
    return _configuredEndpoint(configured);
  }
}

Future<pg.Endpoint> _liveEndpoint(
  Session session,
  DatabaseConfig configured,
) async {
  final live = await session.db.unsafeQuery('''
SELECT current_database(),
       current_setting('port'),
       current_setting('data_directory'),
       current_setting('unix_socket_directories'),
       inet_server_addr()::text
''');
  final row = live.first;
  final database = row[0]! as String;
  final serverPort = int.parse('${row[1]}');
  final address = row[4] as String?;
  final tcp = address != null && address.isNotEmpty;
  final port = _adapterPort(
    tcp: tcp,
    configuredPort: configured.port,
    serverPort: serverPort,
  );
  final host = tcp
      ? (configured.host.isEmpty ? address : configured.host)
      : _connectableSocket(
          _unixSocketFile(row[2]! as String, row[3]! as String, serverPort),
        );
  return _publicationEndpoint(
    host: host,
    port: port,
    database: database,
    username: configured.user,
    password: configured.password,
    unix: !tcp,
  );
}

pg.Endpoint _configuredEndpoint(DatabaseConfig configured) {
  if (configured.host.isEmpty || configured.port == 0) {
    throw StateError(
      'The test role cannot read PostgreSQL socket settings, and the '
      'Serverpod config has no external host and port.',
    );
  }
  return _publicationEndpoint(
    host: configured.host,
    port: configured.port,
    database: configured.name,
    username: configured.user,
    password: configured.password,
    unix: configured.isUnixSocket,
  );
}

int _adapterPort({
  required bool tcp,
  required int configuredPort,
  required int serverPort,
}) => tcp && configuredPort != 0 ? configuredPort : serverPort;

pg.Endpoint _publicationEndpoint({
  required String host,
  required int port,
  required String database,
  required String username,
  required String password,
  required bool unix,
}) => pg.Endpoint(
  host: host,
  port: port,
  database: database,
  username: username,
  password: password,
  isUnixSocket: unix,
);

String _unixSocketFile(String dataDirectory, String sockets, int port) {
  final configured = sockets.split(',').first.trim();
  if (configured.isEmpty) {
    throw StateError('PostgreSQL did not report a unix socket directory');
  }
  final directory = configured.startsWith('/') ? configured : _joinPath(dataDirectory, configured);
  final normalized = directory.endsWith('/') ? directory : '$directory/';
  return _connectableSocket('$normalized.s.PGSQL.$port');
}

/// `sockaddr_un.sun_path` holds 108 bytes, including the trailing NUL.
String _connectableSocket(String absoluteFile) {
  if (_socketFits(absoluteFile)) return absoluteFile;
  final current = Directory.current.absolute.path;
  final prefix = current.endsWith('/') ? current : '$current/';
  if (!absoluteFile.startsWith(prefix)) return absoluteFile;
  final relative = absoluteFile.substring(prefix.length);
  if (_socketFits(relative)) return relative;
  return absoluteFile;
}

bool _socketFits(String path) => utf8.encode(path).length <= 107;

String _joinPath(String base, String relative) {
  final parts = [...base.split('/'), ...relative.split('/')];
  final resolved = <String>[];
  for (final part in parts) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (resolved.isNotEmpty) resolved.removeLast();
      continue;
    }
    resolved.add(part);
  }
  return '/${resolved.join('/')}';
}

Future<void> _ensureRole(PostgresCrudSql sql, String role) async {
  if (role != 'refuge_app' && role != 'powersync_role') {
    throw ArgumentError.value(role, 'role');
  }
  final existing = await sql.query(
    'SELECT 1 FROM pg_roles WHERE rolname = @role',
    {'role': role},
  );
  if (existing.isNotEmpty) return;
  try {
    await sql.execute('CREATE ROLE $role', const {});
  } on pg.ServerException catch (error) {
    if (error.code != '42501') rethrow;
    throw StateError(
      'The test role cannot create $role, and that role is not present.',
    );
  }
}

Future<int> _receipts(PostgresCrudSql sql, String subject) async {
  final rows = await sql.query(
    'SELECT count(*)::int FROM crud_upload_receipts WHERE subject = @subject',
    {'subject': subject},
  );
  return rows.single.single as int;
}

const _hs256Header = {'alg': 'HS256', 'typ': 'JWT', 'kid': 'demo'};

String _signedToken({
  required Map<String, Object?> header,
  required Map<String, Object?> payload,
}) {
  final signingInput = '${_b64Part(header)}.${_b64Part(payload)}';
  final mac = Hmac(sha256, _keyBytes()).convert(utf8.encode(signingInput));
  return '$signingInput.${_b64Part(mac.bytes)}';
}

String _b64Part(Object value) {
  final bytes = value is List<int> ? value : utf8.encode(jsonEncode(value));
  return base64Url.encode(bytes).replaceAll('=', '');
}

List<int> _keyBytes() {
  final padded = _key.padRight(_key.length + ((4 - _key.length % 4) % 4), '=');
  return base64Url.decode(padded);
}
