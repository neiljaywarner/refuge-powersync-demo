import 'dart:convert';
import 'dart:io';

import 'package:refuge_ps_contract_test/contract.dart';
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/token_endpoint.dart';
import 'package:refuge_ps_server/src/crud/crud_endpoint.dart';
import 'package:test/test.dart';

const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';
const _ownerToken =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6Ly9zZWN1cmV0b2tlbi5nb29nbGUuY29tL2RlbW8tcHJvamVjdCIsImV4cCI6MTc5NjU2MjAwMH0.e9kDKung559f-F4YWXlY5e9LsxPICbGyIiMqB1O6GUo4Dn7wcDFGw-2TcCjbjOj9MKJVWykyTCQBdkkdvNzkypmpIa0EjGB59fMEvFjvBulMNOXrPAqLWH2NxbV51AZwoIITrt1qSfSylWhu5YYXpxnGS_dKvXGTYU5iZsJJAzMoje8txqnBsleGwABW6QKyjzjrEF5CfD9SdTpQ4Wu_7K0b7DxRjNPZQEyN5kfafj6URZgkGiYLohqIoALPHdGyl3FKBuNAiyKR5bVViwwQlNdol0VN6q3BkiWhu7jv3iq4oDeGxR4ooqabquXA_x2c-4WngiDi4EHWKqFs5vLDPQ';
const _otherToken =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtNDU2IiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6Ly9zZWN1cmV0b2tlbi5nb29nbGUuY29tL2RlbW8tcHJvamVjdCIsImV4cCI6MTc5NjU2MjAwMH0.aOhN4NH25CECmmeY9PDyOh50QYiSI2ra9difEo5jBEQp5uK-qsOJhbXpgkfOlOzWGBH8E4-9R-2vYxDJkU016SBvCjivEUimxSOTwYQ471LGbsqbuQWk3OvH8HrS2YjIJPoM9-vZzrAgDLEwPAMF38Oejx8vWX4lVSphwUYwHA59F9drNxxVg_ayO63X5dCDijCH9giCe7eZKM4SEDtqVx2pVr8SWVbanmpGbg9hZFrnxsMC7UuU6YJmYAPDV_4XB7Bbx61xpJI8-Vo29JGt18bK03Dc5Qc-y3C3RMN-4zVTI72P4hFViD_2u234sK-DfiNXem6xS9kMq3xNQaIb6w';

void main() {
  test('Serverpod satisfies the shared contract', () async {
    final cert = File(
      '../refuge_ps_server/test/fixtures/firebase_test_cert.pem',
    ).readAsStringSync();
    final store = MemoryCrudStore();
    final now = DateTime.utc(2026, 12, 6, 12);
    final verifier = FirebaseIdTokenVerifier(
      projectId: 'demo-project',
      certificates: {'test-key': cert},
      clock: () => now,
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.method == 'GET' && request.uri.path == '/healthz') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode({'status': 'ok'}));
        await request.response.close();
        return;
      }
      final raw = await utf8.decoder.bind(request).join();
      final int status;
      final Map<String, Object?> body;
      if (request.uri.path == '/api/auth/token') {
        final result = issuePowerSyncToken(
          rawBody: raw,
          verifier: verifier,
          jwtKeyB64Url: _key,
          now: now,
        );
        status = result.status;
        body = result.body;
      } else {
        final result = handleCrud(
          method: request.method,
          path: request.uri.path,
          authorization: request.headers.value(HttpHeaders.authorizationHeader),
          rawBody: raw,
          store: store,
          jwtKeyB64Url: _key,
          now: now,
        );
        status = result.status;
        body = result.body;
      }
      request.response.statusCode = status;
      request.response.headers.contentType = ContentType.json;
      request.response.write(jsonEncode(body));
      await request.response.close();
    });

    final firebaseTokens = {'uid-123': _ownerToken, 'uid-456': _otherToken};
    await expectBackendContract(
      Uri.parse('http://127.0.0.1:${server.port}/'),
      tokenFor: (subject) async {
        final client = HttpClient();
        try {
          final req = await client.postUrl(
            Uri.parse('http://127.0.0.1:${server.port}/api/auth/token'),
          );
          req.headers.contentType = ContentType.json;
          req.write(jsonEncode({'firebaseIdToken': firebaseTokens[subject]}));
          final response = await req.close();
          final body =
              jsonDecode(await utf8.decoder.bind(response).join()) as Map;
          return body['token'] as String;
        } finally {
          client.close(force: true);
        }
      },
    );
  });

  test('the gateway tree stays off this branch until PR #10 lands', () {
    final present = File('../../server/bin/server.dart').existsSync();
    expect(
      present,
      isFalse,
      reason:
          'gateway leg fails closed: server/ is not on this branch. '
          'It is PR #10. This suite does not copy that tree, and it does not '
          'treat a missing gateway as a passed contract.',
    );
  });
}
