import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/server.dart';
import 'package:refuge_ps_server/src/web/routes/health_route.dart';
import 'package:refuge_ps_server/src/auth/demo_token.dart';
import 'package:refuge_ps_server/src/generated/serverpod.dart' as app;
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

/// Test-only HS256 key material (32 decoded bytes). Not a deployed secret.
const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyEhISE';

final DateTime now = .utc(2026, 12, 28, 12);

app.Serverpod _pod() {
  final endpoint = ServerConfig(
    port: 0,
    publicScheme: 'http',
    publicHost: 'localhost',
    publicPort: 0,
  );
  return app.Serverpod(
    [],
    config: ServerpodConfig(apiServer: endpoint, webServer: endpoint),
  );
}

Future<int> _start({String? allowPreProdDemo, String key = _key}) async {
  final pod = _pod();
  // Same registrations as registerRefugeRoutes, minus /batch, which needs a database.
  pod.webServer.addRoute(HealthRoute(), '/healthz');
  registerPowerSyncTokenRoute(
    pod,
    projectId: 'demo-project',
    jwtKeyB64Url: key,
    loadCertificates: () async => throw StateError('no certificate fetch in this test'),
    clock: () => now,
  );
  registerPreProdDemoTokenRoute(
    pod,
    jwtKeyB64Url: key,
    allowPreProdDemo: allowPreProdDemo ?? '',
    clock: () => now,
  );
  await pod.start();
  addTearDown(() => pod.shutdown(exitProcess: false));
  return pod.webServer.port!;
}

Future<(int, String)> _send(int port, String method, String path) async {
  final client = HttpClient();
  addTearDown(client.close);
  final request = await client.openUrl(method, Uri.parse('http://127.0.0.1:$port$path'));
  request.headers.set(HttpHeaders.acceptHeader, 'application/json');
  final response = await request.close();
  return (response.statusCode, await utf8.decoder.bind(response).join());
}

List<int> _b64Decode(String value) => base64Url.decode(base64Url.normalize(value));

Map<String, Object?> _jsonMap(List<int> bytes) =>
    (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();

void main() {
  group('preProdDemoEnabled', () {
    test('only true, ignoring case and surrounding space, enables the route', () {
      for (final value in ['true', 'TRUE', ' True ']) {
        expect(preProdDemoEnabled(value), isTrue, reason: value);
      }
      for (final value in [null, '', 'false', '1', 'yes', 'truthy']) {
        expect(preProdDemoEnabled(value), isFalse, reason: '$value');
      }
    });
  });

  group('POST /api/auth/demo-token', () {
    test('enabled returns 200 with a signed short-lived demo JWT', () async {
      final port = await _start(allowPreProdDemo: 'true');
      final (status, raw) = await _send(port, 'POST', '/api/auth/demo-token');
      expect(status, 200);
      final body = (jsonDecode(raw) as Map).cast<String, Object?>();
      expect(body['userId'], preProdDemoUserId);
      final token = body['token']! as String;
      final parts = token.split('.');
      expect(parts, hasLength(3));

      final header = _jsonMap(_b64Decode(parts[0]));
      expect(header['alg'], 'HS256');
      expect(header['kid'], 'demo');
      final payload = _jsonMap(_b64Decode(parts[1]));
      expect(payload['sub'], 'demo-preprod-member');
      expect(payload['aud'], 'powersync');
      final iat = payload['iat']! as int;
      final exp = payload['exp']! as int;
      expect(iat, now.millisecondsSinceEpoch ~/ 1000);
      expect(exp - iat, preProdDemoTokenTtl.inSeconds);
      expect(exp - iat, lessThanOrEqualTo(const Duration(hours: 1).inSeconds));
      expect(
        body['expiresAt'],
        now.add(preProdDemoTokenTtl).toIso8601String(),
      );

      final expected = Hmac(
        sha256,
        base64Url.decode(base64Url.normalize(_key)),
      ).convert(utf8.encode('${parts[0]}.${parts[1]}'));
      expect(parts[2], base64Url.encode(expected.bytes).replaceAll('=', ''));
    });

    for (final flag in ['', 'false', 'TRUE ']) {
      test('flag "$flag" ${flag == 'TRUE ' ? 'enables' : 'disables'} the route', () async {
        final port = await _start(allowPreProdDemo: flag);
        final (status, _) = await _send(port, 'POST', '/api/auth/demo-token');
        expect(status, flag.trim().toLowerCase() == 'true' ? 200 : 404);
      });
    }

    test('GET is rejected with 405 like /api/auth/token', () async {
      final port = await _start(allowPreProdDemo: 'true');
      final (demo, _) = await _send(port, 'GET', '/api/auth/demo-token');
      final (token, _) = await _send(port, 'GET', '/api/auth/token');
      expect(demo, 405);
      expect(demo, token);
    });

    test('an unusable signing key returns 500 without minting', () async {
      final port = await _start(allowPreProdDemo: 'true', key: 'short');
      final (status, raw) = await _send(port, 'POST', '/api/auth/demo-token');
      expect(status, 500);
      expect(raw.contains('token'), isTrue);
      expect((jsonDecode(raw) as Map)['token'], isNull);
    });

    test('/healthz and /api/auth/token registration are unchanged', () async {
      final port = await _start(allowPreProdDemo: 'true');
      final (health, raw) = await _send(port, 'GET', '/healthz');
      expect(health, 200);
      expect(jsonDecode(raw), {'status': 'ok'});
      final (token, _) = await _send(port, 'POST', '/api/auth/token');
      expect(token, 400);
    });
  });

  group('seed_belong_preprod_demo.sql', () {
    final sql = File('sql/seed_belong_preprod_demo.sql').readAsStringSync();

    test('seeds the Belong tables idempotently for the demo subject', () {
      for (final table in [
        'belong_posts',
        'belong_comments',
        'belong_saved_posts',
        'feature_votes',
      ]) {
        expect(sql, contains('INSERT INTO $table'), reason: table);
      }
      expect(
        'ON CONFLICT (id) DO NOTHING;'.allMatches(sql).length,
        'ON CONFLICT'.allMatches(sql).length,
      );
      expect('ON CONFLICT'.allMatches(sql).length, 7);
      expect(sql, contains("'demo-preprod-member'"));
      expect(sql, contains('BEGIN;'));
      expect(sql.trimRight(), endsWith('COMMIT;'));
    });
  });
}
