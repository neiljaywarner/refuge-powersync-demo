import 'dart:convert';
import 'dart:io';

import 'package:refuge_ps_server/src/auth/powersync_jwt.dart';
import 'package:refuge_ps_server/src/crud/crud_endpoint.dart';
import 'package:test/test.dart';

const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';

void main() {
  final now = DateTime.utc(2026, 12, 6, 12);

  String tokenFor(String subject) => signPowerSyncJwt(
    subject: subject,
    keyB64Url: _key,
    now: now,
  );

  Future<({HttpServer server, MemoryCrudStore store})> serve() async {
    final store = MemoryCrudStore();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final raw = await utf8.decoder.bind(request).join();
      final result = handleCrud(
        method: request.method,
        path: request.uri.path,
        authorization: request.headers.value(HttpHeaders.authorizationHeader),
        rawBody: raw,
        store: store,
        jwtKeyB64Url: _key,
        now: now,
      );
      request.response.statusCode = result.status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(result.body));
      await request.response.close();
    });
    return (server: server, store: store);
  }

  test('a repeated put stays one row and keeps the conflict clause', () async {
    final served = await serve();
    final server = served.server;
    final store = served.store;
    addTearDown(() => server.close(force: true));
    final token = tokenFor('maya');
    final body = {
      'space_id': 'space-1',
      'author_id': 'maya',
      'author_name': 'Maya',
      'body': 'A quiet note',
    };
    for (var i = 0; i < 2; i++) {
      final response = await _send(
        server,
        method: 'PUT',
        path: '/api/crud/sanctuary_reflections/reflection-1',
        token: token,
        body: body,
      );
      expect(response.statusCode, 200);
      expect(response.body['applied'], 1);
    }
    expect(store.rowCount('sanctuary_reflections'), 1);
    final plan = planUpsert(
      table: 'sanctuary_reflections',
      id: 'reflection-1',
      subject: 'maya',
      values: body,
    );
    expect(plan.sql, contains('ON CONFLICT (id) DO UPDATE'));
    expect(plan.sql, contains('author_id = @subject'));
  });

  test('another author cannot overwrite or delete the row', () async {
    final served = await serve();
    final server = served.server;
    final store = served.store;
    addTearDown(() => server.close(force: true));
    await _send(
      server,
      method: 'PUT',
      path: '/api/crud/sanctuary_reflections/reflection-1',
      token: tokenFor('maya'),
      body: {
        'space_id': 'space-1',
        'author_id': 'maya',
        'author_name': 'Maya',
        'body': 'A quiet note',
      },
    );
    final overwrite = await _send(
      server,
      method: 'PUT',
      path: '/api/crud/sanctuary_reflections/reflection-1',
      token: tokenFor('alex'),
      body: {
        'space_id': 'space-1',
        'author_id': 'alex',
        'author_name': 'Alex',
        'body': 'Taken',
      },
    );
    expect(overwrite.statusCode, 403);
    final deleted = await _send(
      server,
      method: 'DELETE',
      path: '/api/crud/sanctuary_reflections/reflection-1',
      token: tokenFor('alex'),
    );
    expect(deleted.statusCode, 403);
    expect(store.rows('sanctuary_reflections').single['body'], 'A quiet note');
  });

  test('the owner can delete the row', () async {
    final served = await serve();
    final server = served.server;
    final store = served.store;
    addTearDown(() => server.close(force: true));
    await _send(
      server,
      method: 'PUT',
      path: '/api/crud/sanctuary_reflections/reflection-1',
      token: tokenFor('maya'),
      body: {
        'space_id': 'space-1',
        'author_id': 'maya',
        'author_name': 'Maya',
        'body': 'A quiet note',
      },
    );
    final deleted = await _send(
      server,
      method: 'DELETE',
      path: '/api/crud/sanctuary_reflections/reflection-1',
      token: tokenFor('maya'),
    );
    expect(deleted.statusCode, 200);
    expect(deleted.body['applied'], 1);
    expect(store.rowCount('sanctuary_reflections'), 0);
  });

  test('a missing token is rejected', () async {
    final served = await serve();
    final server = served.server;
    addTearDown(() => server.close(force: true));
    final response = await _send(
      server,
      method: 'PUT',
      path: '/api/crud/sanctuary_spaces/space-1',
      body: {
        'slug': 'quiet',
        'title': 'Quiet',
        'description': '',
        'sort_order': 1,
      },
    );
    expect(response.statusCode, 401);
  });

  test('an unknown table is rejected', () async {
    final served = await serve();
    final server = served.server;
    addTearDown(() => server.close(force: true));
    final response = await _send(
      server,
      method: 'PUT',
      path: '/api/crud/not_a_table/row-1',
      token: tokenFor('maya'),
      body: {'body': 'nope'},
    );
    expect(response.statusCode, 400);
  });
}

Future<({int statusCode, Map body})> _send(
  HttpServer server, {
  required String method,
  required String path,
  String? token,
  Map<String, Object?>? body,
}) async {
  final client = HttpClient();
  try {
    final req = await client.openUrl(
      method,
      Uri.parse('http://127.0.0.1:${server.port}$path'),
    );
    if (token != null) {
      req.headers.set(HttpHeaders.authorizationHeader, 'Bearer $token');
    }
    if (body != null) {
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
    }
    final response = await req.close();
    final raw = await utf8.decoder.bind(response).join();
    return (statusCode: response.statusCode, body: jsonDecode(raw) as Map);
  } finally {
    client.close(force: true);
  }
}
