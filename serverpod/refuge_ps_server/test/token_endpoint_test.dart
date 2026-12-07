import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/token_endpoint.dart';
import 'package:test/test.dart';

const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';
const _good =
    'eyJhbGciOiJSUzI1NiIsImtpZCI6InRlc3Qta2V5IiwidHlwIjoiSldUIn0.eyJzdWIiOiJ1aWQtMTIzIiwiYXVkIjoiZGVtby1wcm9qZWN0IiwiaXNzIjoiaHR0cHM6Ly9zZWN1cmV0b2tlbi5nb29nbGUuY29tL2RlbW8tcHJvamVjdCIsImV4cCI6MTc5NjU2MjAwMH0.e9kDKung559f-F4YWXlY5e9LsxPICbGyIiMqB1O6GUo4Dn7wcDFGw-2TcCjbjOj9MKJVWykyTCQBdkkdvNzkypmpIa0EjGB59fMEvFjvBulMNOXrPAqLWH2NxbV51AZwoIITrt1qSfSylWhu5YYXpxnGS_dKvXGTYU5iZsJJAzMoje8txqnBsleGwABW6QKyjzjrEF5CfD9SdTpQ4Wu_7K0b7DxRjNPZQEyN5kfafj6URZgkGiYLohqIoALPHdGyl3FKBuNAiyKR5bVViwwQlNdol0VN6q3BkiWhu7jv3iq4oDeGxR4ooqabquXA_x2c-4WngiDi4EHWKqFs5vLDPQ';

void main() {
  test(
    'post /api/auth/token returns a powersync jwt for the same uid',
    () async {
      final cert = File(
        'test/fixtures/firebase_test_cert.pem',
      ).readAsStringSync();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        final raw = await utf8.decoder.bind(request).join();
        final result = issuePowerSyncToken(
          rawBody: raw,
          verifier: FirebaseIdTokenVerifier(
            projectId: 'demo-project',
            certificates: {'test-key': cert},
            clock: () => DateTime.utc(2026, 12, 6, 12),
          ),
          jwtKeyB64Url: _key,
          now: DateTime.utc(2026, 12, 6, 12),
        );
        request.response.statusCode = result.status;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(result.body));
        await request.response.close();
      });

      final client = HttpClient();
      addTearDown(client.close);
      final req = await client.postUrl(
        Uri.parse('http://127.0.0.1:${server.port}/api/auth/token'),
      );
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode({'firebaseIdToken': _good}));
      final response = await req.close();
      final body = jsonDecode(await utf8.decoder.bind(response).join()) as Map;
      expect(response.statusCode, 200);
      expect(body['user'], {'id': 'uid-123'});
      final token = body['token'] as String;
      final payload =
          jsonDecode(
                utf8.decode(_b64(token.split('.')[1])),
              )
              as Map;
      expect(payload['sub'], 'uid-123');
      expect(payload['aud'], 'powersync');
      final header = jsonDecode(utf8.decode(_b64(token.split('.')[0]))) as Map;
      expect(header['kid'], 'demo');
      final mac = Hmac(sha256, _b64(_key)).convert(
        utf8.encode('${token.split('.')[0]}.${token.split('.')[1]}'),
      );
      expect(_b64e(mac.bytes), token.split('.')[2]);
    },
  );
}

List<int> _b64(String value) {
  final normalized = value.padRight(
    value.length + ((4 - value.length % 4) % 4),
    '=',
  );
  return base64Url.decode(normalized);
}

String _b64e(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');
