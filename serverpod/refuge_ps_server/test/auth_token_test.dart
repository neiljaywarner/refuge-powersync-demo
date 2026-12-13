import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';
import 'package:crypto/crypto.dart';
import 'package:refuge_ps_server/src/auth/firebase_id_token.dart';
import 'package:refuge_ps_server/src/auth/powersync_token.dart';
import 'package:refuge_ps_server/src/web/routes/token_route.dart';
import 'package:serverpod/serverpod.dart';
import 'package:test/test.dart';

/// Fixed clock for every token in this file.
final DateTime now = .utc(2026, 12, 6, 12);

/// Same placeholder key material the gateway tests use. Not a production secret.
const _key = 'c2VjcmV0LWtleS1tYXRlcmlhbC0zMi1ieXRlcyE';

void main() {
  late RSAPrivateKey privateKey;
  late String certificate;

  setUpAll(() {
    // Test-only key, generated in process. CI does not call Google.
    final pair = CryptoUtils.generateRSAKeyPair();
    privateKey = pair.privateKey as RSAPrivateKey;
    final publicKey = pair.publicKey as RSAPublicKey;
    final csr = X509Utils.generateRsaCsrPem(
      const {'CN': 'test-firebase'},
      privateKey,
      publicKey,
    );
    certificate = X509Utils.generateSelfSignedCertificate(
      privateKey,
      csr,
      365,
    );
  });

  FirebaseIdTokenVerifier verifier() => FirebaseIdTokenVerifier(
    projectId: 'demo-project',
    certificates: {'test-key': certificate},
    clock: () => now,
  );

  String firebaseToken({
    String aud = 'demo-project',
    String iss = 'https://securetoken.google.com/demo-project',
    int? exp,
    String sub = 'uid-123',
    String kid = 'test-key',
    RSAPrivateKey? key,
  }) => _sign(
    key ?? privateKey,
    kid: kid,
    claims: {
      'sub': sub,
      'aud': aud,
      'iss': iss,
      'exp': exp ?? _seconds(now.add(const .new(hours: 1))),
    },
  );

  test('a valid firebase token yields its sub as the uid', () {
    expect(verifier().verify(firebaseToken()).uid, 'uid-123');
  });

  test('a bad signature is rejected', () {
    expect(
      () => verifier().verify(_tamper(firebaseToken())),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the wrong audience is rejected', () {
    expect(
      () => verifier().verify(firebaseToken(aud: 'other-project')),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the wrong issuer is rejected', () {
    expect(
      () => verifier().verify(
        firebaseToken(iss: 'https://securetoken.google.com/other-project'),
      ),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('an expired token is rejected', () {
    expect(
      () => verifier().verify(
        firebaseToken(exp: _seconds(now.subtract(const .new(seconds: 5)))),
      ),
      throwsA(isA<FirebaseTokenException>()),
    );
  });

  test('the minter returns an hs256 powersync jwt for that uid', () {
    final token = signPowerSyncJwt(
      subject: 'uid-123',
      keyB64Url: _key,
      now: now,
    );
    final [headerPart, payloadPart, signaturePart] = token.split('.');
    final header = _jsonMap(_b64Decode(headerPart));
    final payload = _jsonMap(_b64Decode(payloadPart));
    expect(header['alg'], 'HS256');
    expect(header['kid'], 'demo');
    expect(payload['sub'], 'uid-123');
    expect(payload['aud'], 'powersync');
    expect(payload['iat'], _seconds(now));
    expect(payload['exp'], _seconds(now.add(const .new(hours: 1))));
    final mac = Hmac(sha256, _b64Decode(_key)).convert(
      utf8.encode('$headerPart.$payloadPart'),
    );
    expect(_b64(mac.bytes), signaturePart);
  });

  test(
    'post /api/auth/token returns the powersync jwt and the same uid',
    () async {
      final firebase = firebaseToken();
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        unawaited(_serve(request, verifier()));
      });

      final client = HttpClient();
      addTearDown(client.close);
      final request = await client.postUrl(
        Uri.parse('http://127.0.0.1:${server.port}/api/auth/token'),
      );
      request.headers.contentType = .json;
      request.write(jsonEncode({'firebaseIdToken': firebase}));
      final response = await request.close();
      final raw = await utf8.decoder.bind(response).join();
      expect(response.statusCode, 200);
      final body = jsonDecode(raw);
      expect(body, isA<Map>());
      final map = body as Map;
      expect(map['user'], {'id': 'uid-123'});
      expect(raw.contains(firebase), isFalse);
      final token = map['token'] as String;
      expect(_jsonMap(_b64Decode(token.split('.')[1]))['sub'], 'uid-123');
      expect(_jsonMap(_b64Decode(token.split('.')[0]))['kid'], 'demo');
    },
  );

  test('a rejected firebase token is unauthorized and is not echoed', () {
    final firebase = _tamper(firebaseToken());
    final result = issuePowerSyncToken(
      rawBody: jsonEncode({'firebaseIdToken': firebase}),
      verifier: verifier(),
      jwtKeyB64Url: _key,
      now: now,
    );
    expect(result.status, 401);
    expect(result.body.containsKey('token'), isFalse);
    expect(jsonEncode(result.body).contains(firebase), isFalse);
  });

  test('a body without firebaseIdToken is rejected', () {
    final result = issuePowerSyncToken(
      rawBody: '{}',
      verifier: verifier(),
      jwtKeyB64Url: _key,
      now: now,
    );
    expect(result.status, 400);
  });

  test('the token route accepts only post', () {
    final route = TokenRoute(
      projectId: 'demo-project',
      jwtKeyB64Url: _key,
      loadCertificates: () async => {'test-key': certificate},
      clock: () => now,
    );
    expect(route.methods, {Method.post});
  });

  test(
    'certificate fetch reads an injected document and does not call google',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) {
        request.response
          ..statusCode = 200
          ..headers.contentType = .json
          ..write(jsonEncode({'test-key': certificate}));
        unawaited(request.response.close());
      });

      final certs = await fetchSecureTokenCertificates(
        url: Uri.parse('http://127.0.0.1:${server.port}/certs'),
      );
      expect(certs['test-key'], certificate);
    },
  );
}

int _seconds(DateTime time) => time.millisecondsSinceEpoch ~/ 1000;

String _sign(
  RSAPrivateKey key, {
  required String kid,
  required Map<String, Object?> claims,
}) {
  final header = _b64Json({'alg': 'RS256', 'kid': kid, 'typ': 'JWT'});
  final payload = _b64Json(claims);
  final input = '$header.$payload';
  final signature = CryptoUtils.rsaSign(
    key,
    Uint8List.fromList(utf8.encode(input)),
  );
  return '$input.${_b64(signature)}';
}

String _tamper(String token) {
  final parts = token.split('.');
  final bytes = Uint8List.fromList(_b64Decode(parts[2]));
  bytes[0] ^= 0xff;
  return '${parts[0]}.${parts[1]}.${_b64(bytes)}';
}

Future<void> _serve(
  HttpRequest request,
  FirebaseIdTokenVerifier verifier,
) async {
  final raw = await utf8.decoder.bind(request).join();
  final result = issuePowerSyncToken(
    rawBody: raw,
    verifier: verifier,
    jwtKeyB64Url: _key,
    now: now,
  );
  request.response.statusCode = result.status;
  request.response.headers.contentType = .json;
  request.response.write(jsonEncode(result.body));
  await request.response.close();
}

String _b64(List<int> bytes) => base64Url.encode(bytes).replaceAll('=', '');

List<int> _b64Decode(String value) =>
    base64Url.decode(base64Url.normalize(value));

String _b64Json(Map<String, Object?> value) =>
    _b64(utf8.encode(jsonEncode(value)));

Map<String, Object?> _jsonMap(List<int> bytes) =>
    (jsonDecode(utf8.decode(bytes)) as Map).cast<String, Object?>();
